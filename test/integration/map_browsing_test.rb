require 'test_helper'

class MapBrowsingTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  test 'the second page of public maps respects sort order and page size' do
    %w[Birch Cedar Ash].each { |title| create(:basic_map, title: title, public: true) }
    create(:basic_map, title: 'Acacia', public: false)

    get maps_path(format: :json), params: { sort_key: 'title', sort_order: 'asc', page: 2, per_page: 2 }

    assert_response :success
    page = JSON.parse(response.body)
    assert_equal ['Cedar'], page.fetch('items').pluck('title')
    assert_equal 2, page.fetch('current_page')
    assert_equal 2, page.fetch('total_pages')
    assert_equal 3, page.fetch('total_entries')
  end

  test 'tag RSS includes a parseable publication time for a tagged map' do
    map = create(:basic_map, public: true, tag_list: 'atlas')
    get tag_maps_path(format: :rss, id: 'atlas')
    assert_response :success
    item = Nokogiri::XML(response.body).at_xpath('/rss/channel/item')
    assert_equal map_url(map), item.at_xpath('link').text
    assert_equal map.created_at.to_i, Time.rfc2822(item.at_xpath('pubDate').text).to_i
  end

  test 'activity pages link to feeds over HTTPS' do
    https!
    sign_in create(:admin)
    map = create(:basic_map)
    get activity_path
    assert_response :success
    assert_select 'a[href=?]', activity_url(format: :rss, protocol: 'https')
    get map_activity_path(map)
    assert_response :success
    assert_select 'a[href=?]', map_activity_url(map, format: :rss, protocol: 'https')
  end

  test 'authenticated map activity RSS includes the creation audit time' do
    sign_in create(:admin)
    map = create(:basic_map)
    audit = map.audits.find_by!(action: 'create')
    get map_activity_path(map, format: :rss)
    assert_response :success
    item = Nokogiri::XML(response.body).at_xpath('/rss/channel/item')
    assert_equal activity_details_url(audit), item.at_xpath('link').text
    assert_equal audit.created_at.to_i, Time.rfc2822(item.at_xpath('pubDate').text).to_i
  end

  test 'a localized page restores the calling thread locale' do
    I18n.with_locale(:ja) do
      get about_path(locale: :nl)
      assert_response :success
      assert_select '.selected-locale', /\(nl\)/
      assert_equal :ja, I18n.locale
    end
  end

  test 'recent rectifications show public warped and published maps only' do
    stub_request(:get, 'https://thinkwhere.wordpress.com/tag/mapwarper/feed/').to_return(
      body: '<rss><channel><title>News</title><link>https://thinkwhere.wordpress.com/</link></channel></rss>'
    )
    create(:index_map, title: 'Published sheet', status: :published)
    create(:index_map, title: 'Warped sheet', status: :warped)
    create(:index_map, title: 'Private sheet', public: false, status: :warped)
    create(:index_map, title: 'Pending sheet', status: :available)
    create(:index_map, title: 'In progress', status: :warping)

    get root_path
    assert_response :success
    assert_equal ['Warped sheet', 'Published sheet'], css_select('#map_list .maplist_title a').map(&:text)
  end

  test 'visitors can read mosaic comments and follow the login link' do
    layer = create(:layer, is_visible: true)
    layer.comments.create!(user: create(:user), comment: 'Sheet 2 covers the station.')

    get comments_layer_path(layer)
    assert_response :success
    assert_select '.comment_text', text: 'Sheet 2 covers the station.'
    assert_select 'textarea#comment_comment', count: 0
    link = assert_select('a', text: 'Log in to add a comment', count: 1).first

    get link['href']
    assert_response :success
    assert_select "form[action='#{user_session_path}']" do
      assert_select 'input#user_email'
      assert_select 'input#user_password'
    end
  end

  test 'the mosaic comments tab offers login to visitors and a comment form to signed-in users' do
    layer = create(:layer, is_visible: true)
    get comments_layer_path(layer), xhr: true
    assert_response :success
    assert_select "a[href='#{new_user_session_path}']", text: 'Log in to add a comment'

    sign_in create(:user)
    get comments_layer_path(layer), xhr: true
    assert_response :success
    assert_select "form[action='#{comments_path}']" do
      assert_select 'textarea#comment_comment'
      assert_select "input[name='commentable[commentable_id]'][value='#{layer.id}']"
      assert_select "input[name='commentable[commentable]'][value='Layer']"
    end
  end

  test 'basemap search only includes tile templates for mosaics with rectified sheets' do
    layer = create(:layer, name: 'Hilltown', is_visible: true)
    get search_path(format: :json, query: 'Hilltown', locale: :nl)
    assert_response :success
    result = JSON.parse(response.body).fetch('data').first
    assert_equal layer.name, result.fetch('title')
    refute result.key?('tiles')

    layer.maps << create(:warped_map)
    layer.update_counts
    get search_path(format: :json, query: 'Hilltown', locale: :nl)
    assert_response :success
    assert_equal "#{request.base_url}/mosaics/tile/#{layer.id}/{z}/{x}/{y}.png",
                 JSON.parse(response.body).fetch('data').first.fetch('tiles')
  end

  test 'basemap search links to real placeholder assets and preserves uploaded thumbnails' do
    missing = create(:basic_map, title: 'Hilltown missing', status: :warped, public: true)
    empty = create(:layer, name: 'Hilltown empty', is_visible: true)
    restricted = create(:layer, name: 'Hilltown restricted', is_visible: true)
    restricted.maps << create(:available_map, public: false)
    sheet = create(:index_map, title: 'Hilltown sheet', status: :warped, public: true)
    mosaic = create(:layer, name: 'Hilltown mosaic', is_visible: true)
    mosaic.maps << sheet

    get search_path(format: :json, query: 'Hilltown')
    assert_response :success
    thumbs = response.parsed_body.fetch('data').to_h { |item| item.values_at('title', 'thumb') }
    assert_equal sheet.upload.url(:thumb), thumbs.fetch(sheet.title)
    assert_equal sheet.upload.url(:thumb), thumbs.fetch(mosaic.name)
    { missing.title => 'missing.png', empty.name => 'missing.png', restricted.name => 'private.png' }.each do |title, filename|
      get URI.join(map_url(sheet), thumbs.fetch(title)).to_s
      assert_response :success
      assert_equal 'image/png', response.media_type
      assert_equal File.binread(Rails.root.join('app/assets/images', filename)), response.body.b
    end
  end

  test 'mosaic outline data follows the sheet list permissions' do
    layer = create(:layer_with_warped_maps, is_visible: true)
    public_sheet = layer.maps.first!
    private_sheet = create(:warped_map, upload_file_name: 'private.png', public: false)
    layer.maps << private_sheet
    layer.update_counts

    get layer_path(layer)
    assert_response :success
    outlines = JSON.parse(css_select('#map').first['data-outlines'])
    assert_equal [public_sheet.id], outlines.fetch('sheets').pluck('id')

    sign_in create(:editor)
    get layer_path(layer)
    assert_response :success
    outlines = JSON.parse(css_select('#map').first['data-outlines'])
    assert_equal [public_sheet.id, private_sheet.id], outlines.fetch('sheets').pluck('id')
  end

  test 'changing map type from a mosaic returns the confirmation to the form' do
    sign_in create(:editor)
    layer = create(:layer_with_maps)
    map = layer.maps.first!
    post map_type_map_path(map), params: { layerid: layer.id, map: { map_type: 'index' } }, xhr: true
    assert_response :success
    assert_equal 'Map has changed. Map type: index', response.body
    assert_equal :index, map.reload.map_type
  end

  test 'the warped preview addresses the associated mosaic with its own id' do
    layer = create(:layer_with_warped_maps, is_visible: true)
    map = layer.maps.first!
    %i[gcp_1 gcp_2 gcp_3].each { |point| create(point, map: map) }
    get warped_map_path(map)
    assert_response :success
    sources = JSON.parse(response.body.match(/var warpedImagery = (.+);/)[1])
    assert_equal "#{tile_map_base_path(map)}/", sources.dig('tiles', 'path')
    assert_equal [layer.id.to_s], sources.fetch('mosaics').keys
    mosaic = sources.fetch('mosaics').fetch(layer.id.to_s)
    assert_equal "#{tile_layer_base_path(layer)}/", mosaic.fetch('path')
    assert_predicate mosaic.fetch('version'), :present?
    refute_equal sources.dig('tiles', 'version'), mosaic.fetch('version')
  end

  test 'empty and private mosaic thumbnails redirect to the actual placeholder assets' do
    layer = create(:layer)
    get thumb_layer_path(layer)
    assert_redirected_to ActionController::Base.helpers.image_path('missing.png')
    get wms_layer_path(layer), params: { request: 'GetLegendGraphic', service: 'WMS' }
    assert_redirected_to ActionController::Base.helpers.image_path('missing.png')
    map = create(:available_map, public: false)
    layer.maps << map
    get thumb_layer_path(layer)
    assert_redirected_to ActionController::Base.helpers.image_path('private.png')
    map.update!(public: true)
    get thumb_layer_path(layer)
    assert_redirected_to map.upload.url(:thumb)
    get wms_layer_path(layer), params: { request: 'GetLegendGraphic', service: 'WMS' }
    assert_redirected_to map.upload.url(:thumb)
  end

  test 'JPEG comments containing non-UTF-8 bytes do not prevent RGB import' do
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'scan.jpg')
      system('gdal_translate', '-q', '-of', 'JPEG', Rails.root.join('test/fixtures/data/100x70map.png').to_s, path, exception: true)
      jpeg = File.binread(path)
      # Insert a Latin-1 JPEG comment immediately after the start-of-image marker.
      jpeg.insert(2, "\xFF\xFE\x00\x06caf\xE9".b)
      File.binwrite(path, jpeg)
      File.open(path) do |file|
        map = Map.create!(title: 'Scan', upload: file)
        assert_equal :available, map.reload.status
        output, error, status = Open3.capture3("#{GDAL_PATH}gdalinfo", '-json', map.unwarped_filename)
        assert status.success?, error
        assert_equal %w[Red Green Blue], JSON.parse(output).fetch('bands').pluck('colorInterpretation')
      end
    end
  end
end
