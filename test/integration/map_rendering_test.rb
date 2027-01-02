require 'test_helper'
require_relative '../../lib/production_cache'
require_relative '../../lib/render_cache_metrics'
require 'open3'
require 'tempfile'
require 'tmpdir'

class MapRenderingTest < ActionDispatch::IntegrationTest
  WEST = [50, 100, 200].freeze
  EAST = [200, 50, 100].freeze
  ORIGINAL = [100, 200, 50].freeze
  GET_MAP = {
    'SERVICE' => 'WMS', 'VERSION' => '1.1.1', 'REQUEST' => 'GetMap',
    'BBOX' => '-2,-2,2,2', 'SRS' => 'EPSG:4326', 'WIDTH' => '256',
    'HEIGHT' => '256', 'FORMAT' => 'image/png', 'TRANSPARENT' => 'TRUE'
  }.freeze

  setup do
    WebMock.disable_net_connect!(allow: LOCAL_RENDER_REQUEST)
    @created_files = []
    @map = Map.create!(title: 'West sheet')
    east_map = Map.create!(title: 'East sheet')
    @map.update_columns(filename: "renderer-original-#{@map.id}.tif")
    @map.update!(status: :warped)
    east_map.update!(status: :warped)

    write_raster(@map.warped_filename, WEST, -2, 0)
    write_raster(east_map.warped_filename, EAST, 0, 2)
    write_raster(@map.unwarped_filename, ORIGINAL, -2, 0)
    @layer = Layer.create!(name: 'Public mosaic', is_visible: true)
    @layer.maps << [@map, east_map]
    @layer.update_counts
    run_gdal('gdaltindex', '-write_absolute_path', @layer.tileindex_path,
             @map.warped_filename, east_map.warped_filename)
    @created_files.concat(Dir[@layer.tileindex_path.sub(/\.shp\z/, '.*')])

    @private_layer = Layer.create!(name: 'Private mosaic', is_visible: false)
    @private_layer.maps << @map
    @private_layer.update_counts
  end

  teardown do
    WebMock.disable_net_connect!
    FileUtils.rm_f(@created_files)
  end

  test 'WMS rejects missing operations and literal export placeholders before rendering' do
    invalid = [
      { locale: 'ca?request=GetMap', srs: '{proj}', BBOX: '{bbox}', width: '{width}', height: '{height}' },
      GET_MAP.except('REQUEST'),
      GET_MAP.merge('REQUEST' => ' '),
      GET_MAP.merge('BBOX' => '{bbox}'),
      GET_MAP.merge('SRS' => '{proj}'),
      GET_MAP.merge('WIDTH' => '{width}'),
      GET_MAP.merge('HEIGHT' => '{height}')
    ]
    without_renderer do
      [wms_map_path(@map), wms_layer_path(@layer)].each do |url|
        invalid.each do |query|
          get url, params: query
          assert_response :bad_request, "#{url} #{query.inspect}"
        end
      end
    end
  end

  test 'map WMS, unwarped preview, and XYZ return the requested raster' do
    headers = { 'Origin' => 'https://viewer.example.org' }
    get "/maps/wms/#{@map.id}", params: GET_MAP, headers: headers
    assert_equal '*', response.headers['Access-Control-Allow-Origin']
    assert_png_pixel(WEST, 64)

    get "/maps/wms/#{@map.id}", params: GET_MAP.merge('STATUS' => 'unwarped')
    assert_png_pixel(ORIGINAL, 64)

    get "/maps/tile/#{@map.id}/8/127/127", headers: headers
    assert_equal '*', response.headers['Access-Control-Allow-Origin']
    assert_png_pixel(WEST, 128)

    get "/maps/tile/#{@map.id}", params: { z: 8, x: 127, y: 127 }
    assert_png_pixel(WEST, 128)
  end

  test 'mosaic WMS, XYZ, and layer aliases preserve both sheets' do
    ["/mosaics/wms/#{@layer.id}", "/layers/wms/#{@layer.id}", "/layers/#{@layer.id}/wms"].each do |url|
      get url, params: GET_MAP
      assert_png_pixel(WEST, 64)
      assert_png_pixel(EAST, 192)
    end

    get "/mosaics/wms", params: GET_MAP.merge("id" => @layer.id)
    assert_png_pixel(EAST, 192)

    ["/mosaics/tile/#{@layer.id}", "/layers/tile/#{@layer.id}"].each do |url|
      get "#{url}/8/128/127"
      assert_png_pixel(EAST, 128)

      get url, params: { z: 8, x: 128, y: 127 }
      assert_png_pixel(EAST, 128)
    end
  end

  test 'current map and mosaic URLs share their Rails entry and revalidate even after eviction' do
    Rails.stubs(:cache).returns(ActiveSupport::Cache::MemoryStore.new)
    [@map, @layer].each do |resource|
      base = resource == @map ? tile_map_base_path(resource) : tile_layer_base_path(resource)
      tile = "#{base}/8/127/127.png"
      get tile
      assert_png_pixel(WEST, 128)
      assert_includes response.headers.fetch('Cache-Control'), 'no-cache'
      tag = response.headers.fetch('ETag')
      version = response.headers.fetch('MapWarper-Image-Version')
      without_renderer do
        get tile, params: { v: version }
        assert_png_pixel(WEST, 128)
        assert_immutable
        assert_equal tag, response.headers.fetch('ETag')
        Rails.cache.clear
        get tile, headers: { 'If-None-Match' => tag }
        assert_response :not_modified
        assert_includes response.headers.fetch('Cache-Control'), 'no-cache'
        get tile, params: { v: version }, headers: { 'If-None-Match' => tag }
        assert_response :not_modified
        assert_immutable
      end

      get tile, params: { v: 'invented' }
      assert_png_pixel(WEST, 128)
      assert_includes response.headers.fetch('Cache-Control'), 'no-store'
      get tile.sub('/127/127.png', '/128/127.png'), headers: { 'If-None-Match' => tag }
      assert_response :success
      refute_equal tag, response.headers.fetch('ETag')
    end
  end

  test 'versioned WMS validates the request and excludes capabilities, probes and nonpublic images' do
    get wms_map_path(@map), params: GET_MAP
    version = response.headers.fetch('MapWarper-Image-Version')
    get wms_map_path(@map), params: GET_MAP.merge(v: version)
    assert_png_pixel(WEST, 64)
    assert_immutable
    tag = response.headers.fetch('ETag')
    get wms_map_path(@map), params: GET_MAP.merge(v: version, STATUS: 'unwarped'), headers: { 'If-None-Match' => tag }
    assert_png_pixel(ORIGINAL, 64)
    assert_immutable
    get wms_map_path(@map), params: { service: 'WMS', request: 'GetCapabilities', v: version }
    assert_response :success
    assert_includes response.headers.fetch('Cache-Control'), 'no-store'
    get "/maps/tile/#{@map.id}/8/127/127.png?monitor=42"
    assert_includes response.headers.fetch('Cache-Control'), 'no-store'

    get wms_layer_path(@layer), params: { service: 'WMS', request: 'GetCapabilities', version: '1.1.1' },
                                headers: { 'Origin' => 'https://viewer.example.org' }
    assert_response :success
    assert_includes response.headers.fetch('Access-Control-Expose-Headers'), 'MapWarper-Image-Version'
    layer_version = response.headers.fetch('MapWarper-Image-Version')
    get "/layers/wms/#{@layer.id}", params: GET_MAP.merge(v: layer_version)
    assert_png_pixel(WEST, 64)
    assert_immutable
    @map.update!(public: false)
    get wms_map_path(@map), params: GET_MAP
    refute response.headers.key?('MapWarper-Image-Version')
    assert_includes response.headers.fetch('Cache-Control'), 'no-store'
    get wms_layer_path(@layer), params: GET_MAP.merge(v: layer_version)
    assert_includes response.headers.fetch('Cache-Control'), 'no-store'
    @map.update!(public: true)
    @layer.update!(is_visible: false)
    get wms_layer_path(@layer), params: GET_MAP
    refute response.headers.key?('MapWarper-Image-Version')
    assert_includes response.headers.fetch('Cache-Control'), 'no-store'
  end

  test 'a MapServer exception is never retained under an immutable URL' do
    Rails.stubs(:cache).returns(ActiveSupport::Cache::MemoryStore.new)
    get wms_layer_path(@layer), params: GET_MAP
    version = response.headers.fetch('MapWarper-Image-Version')
    invalid = GET_MAP.merge('FORMAT' => 'image/not-a-format', 'v' => version)
    get wms_layer_path(@layer), params: invalid
    assert_includes response.body, 'ServiceException'
    assert_includes response.headers.fetch('Cache-Control'), 'no-store'
    without_renderer do
      get wms_layer_path(@layer), params: invalid
      assert_response :service_unavailable
      assert_includes response.headers.fetch('Cache-Control'), 'no-store'
    end
  end

  test 'a mosaic page that builds missing bounds links to the newly published index' do
    assert_nil @layer.bbox
    get layer_path(@layer)
    assert_response :success
    tiles = JSON.parse(response.body.match(/var mosaicTiles = (.+);/)[1])
    assert_predicate @layer.reload.bbox, :present?
    get "#{tiles.fetch('path')}8/127/127.png", params: { v: tiles.fetch('version') }
    assert_png_pixel(WEST, 128)
    assert_immutable
  end

  test 'XYZ rejects invalid path and query coordinates for maps and both mosaic routes' do
    ["/maps/tile/#{@map.id}", "/mosaics/tile/#{@layer.id}", "/layers/tile/#{@layer.id}"].each do |base|
      %w[z/x/y 1/2/0 1/0/2 0/0/-1 1/1x/0 2/0/1.5 31/0/0 999999/0/0].each do |suffix|
        get "#{base}/#{suffix}"
        assert_response :bad_request, suffix
      end
      [{}, { z: 1, x: 0 }, { z: 'z', x: 'x', y: 'y' }, { z: 0, x: [0], y: 0 },
       { z: -1, x: 0, y: 0 }, { z: 1, x: 0, y: 2 }].each do |query|
        get base, params: query
        assert_response :bad_request, query.inspect
      end
      get "#{base}/0/0/0.png"
      assert_response :success
      assert_equal 'image/png', response.media_type
    end
  end

  test 'unrectified maps and mosaics do not offer imagery and retain source access' do
    @map.update!(status: :available)
    @private_layer.update_counts
    get wms_map_path(@map), params: GET_MAP
    assert_response :no_content
    get wms_map_path(@map), params: GET_MAP.merge('STATUS' => 'unwarped')
    assert_png_pixel(ORIGINAL, 64)
    [tile_map_base_path(@map), tile_layer_base_path(@private_layer)].each do |base|
      get "#{base}/0/0/0.png"
      assert_response :no_content
    end
    [map_path(@map), layer_path(@private_layer)].each do |url|
      get url
      assert_response :success
      assert_select '#export_window a[href*="/tile/"], #export_window a[href*="GetCapabilities"], #export_window .tile-template', count: 0
    end
    [map_path(@map, format: :kml), layer_path(@private_layer, format: :kml)].each do |url|
      get url
      assert_response :not_found
    end
    admin = create(:admin)
    post user_session_path, params: { user: { email: admin.email, password: 'password' } }
    [export_map_path(@map), export_layer_path(@private_layer)].each do |page|
      get page
      assert_response :success
      assert_select 'input[readonly].tile-template, input[readonly].josm-template', count: 0
      assert_empty css_select('a[href]').map { |a| a['href'] }.grep(%r{/tile/|GetCapabilities|\.kml|/export\.(tif|png|aux_xml)})
    end
    get export_map_path(@map)
    assert_select 'a[href*="gcps.csv"]'
  end

  test 'map and mosaic exports keep capabilities clickable and JOSM templates copyable' do
    admin = create(:admin)
    post user_session_path, params: { user: { email: admin.email, password: 'password' } }
    assert_response :redirect

    exports = [
      [export_map_path(@map), wms_map_path(@map), [[WEST, 64]]],
      [export_layer_path(@layer, locale: :nl), wms_layer_path(@layer), [[WEST, 64], [EAST, 192]]]
    ]
    exports.each do |page, endpoint, samples|
      get page
      assert_response :success
      assert_empty css_select('a[href]').map { |a| CGI.unescape(a['href']) }.grep(/\{(?:proj|bbox|height|width)\}/)
      assert_select 'a[href*="/tile/"]', count: 0
      tile_url = "#{request.base_url}#{endpoint.sub('/wms/', '/tile/')}/{z}/{x}/{y}.png"
      %w[#export_window .export-tab-container].each do |container|
        assert_equal tile_url, assert_select("#{container} input[readonly].tile-template", count: 1).first['value']
      end
      template = assert_select('input[readonly].josm-template', count: 1).first['value']
      assert_equal %w[bbox height proj width], template.scan(/\{(\w+)\}/).flatten.sort
      assert template.start_with?("#{request.base_url}#{endpoint}?service=WMS&"), template
      capabilities = assert_select('.export-tab-container a[href*="GetCapabilities"]', count: 1).first['href']

      get capabilities
      assert_response :success
      assert_equal 'WMT_MS_Capabilities', Nokogiri::XML(response.body).root.name

      { 'EPSG:4326' => '-2,-2,2,2', 'EPSG:3857' => '-222684,-222684,222684,222684' }.each do |srs, bbox|
        get template.gsub('{proj}', srs).gsub('{width}', '256').gsub('{height}', '256').gsub('{bbox}', bbox)
        samples.each { |color, x| assert_png_pixel(color, x) }
      end
    end
  end

  test 'localized map and mosaic KML exports serve regional overlays over HTTPS' do
    @map.update!(bbox: '-2,-2,0,2')
    @layer.update!(bbox: '-2,-2,2,2', depicts_year: '1900')
    https!
    admin = create(:admin)
    post user_session_path, params: { user: { email: admin.email, password: 'password' } }
    exports = [export_map_path(@map, locale: :nl), export_layer_path(@layer, locale: :ja)].map do |path|
      get path
      assert_response :success
      assert_select('.export-tab-container a[href*=".kml"]', count: 1).first['href']
    end

    reset! # Google Earth fetches the export and its linked resources anonymously.
    map = fetch_kml(exports.first)
    assert_equal @map.title, map.at_xpath('//Document/name').text
    assert_nil map.at_xpath('//TimeStamp')
    assert_kml_overlay(map, [-2, -2, 0, 2], WEST)

    mosaic = fetch_kml(exports.last)
    assert_equal @layer.name, mosaic.at_xpath('//Document/name').text
    assert_equal '1900', mosaic.at_xpath('//NetworkLink/TimeStamp/when').text
    tile = assert_kml_overlay(mosaic, [-2, -2, 2, 2], EAST)
    assert_equal '1900', tile.at_xpath('//GroundOverlay/TimeStamp/when').text
  end

  test 'map and mosaic KML reject malformed and unusable regional requests' do
    invalid = [
      '', ',,,,1', '0.0', '0,0,0,0,2]]', '0,0,0,0,1',
      '0,0,1,1', '0,0,1,1,1,', '0,0,1,1,1,2', '0,0,1,1,2]]',
      'bad,0,1,1,1', '0,0,0x10,1,1', '0,0,NaN,1,1', '0,0,1,1e999,1',
      '1,0,1,1,1', '0,1,1,1,1', '1,0,-1,1,1', '0,1,1,-1,1',
      '-181,0,1,1,1', '0,-91,1,1,1', '0,0,181,1,1', '0,0,1,91,1',
      '0,0,1,1,1.5', '0,0,1,1,2147483648', '0,0,1,1,-2147483649',
      ['0,0,1,1,1'], { west: '0' }
    ]
    [map_path(@map, format: :kml), layer_path(@layer, format: :kml)].each do |path|
      invalid.each do |dbox|
        get path, params: { DBOX: dbox }
        assert_response :bad_request, "#{path} DBOX=#{dbox.inspect}"
        assert_empty response.body
        assert_nil request.env['action_dispatch.exception']
      end
    end
  end

  test 'regional KML accepts geographic limits and never links to an overflowing draw order' do
    options = { format: :kml, protocol: 'https', DBOX: '-1.8e2,-90,180,90,2147483647' }
    [map_url(@map, options), layer_url(@layer, options)].each do |url|
      tile = fetch_kml(url)
      assert_equal '2147483647', tile.at_xpath('//GroundOverlay/drawOrder').text
      assert_empty tile.xpath('//NetworkLink')
      image = tile.at_xpath('//GroundOverlay/Icon/href').text
      assert_equal 'https', URI(image).scheme
      assert_equal '-180.0,-90.0,180.0,90.0', Rack::Utils.parse_query(URI(image).query).fetch('bbox')
    end
  end

  test 'regional KML stops subdividing when a midpoint rounds to an edge' do
    tile = fetch_kml(map_url(@map, format: :kml, protocol: 'https', DBOX: '1,0,1.0000000000000002,1,53'))
    assert_equal '53', tile.at_xpath('//GroundOverlay/drawOrder').text
    assert_empty tile.xpath('//NetworkLink')
  end

  test 'retired aggregate WMS returns 404 for an existing mosaic' do
    url = "/layers/#{@layer.id}/wms2"
    get url, params: GET_MAP.merge('REQUEST' => 'GetCapabilities')
    assert_response :not_found

    get url, params: GET_MAP.merge('LAYERS' => "layer_#{@layer.id}")
    assert_response :not_found
  end

  test 'an unavailable renderer returns a non-cacheable service error' do
    previous_socket = ENV['MAPSCRIPT_SOCKET']
    Dir.mktmpdir do |directory|
      ENV['MAPSCRIPT_SOCKET'] = File.join(directory, 'missing.sock')

      get "/mosaics/tile/#{@layer.id}/8/128/127"

      assert_response :service_unavailable
      assert_includes response.headers['Cache-Control'], 'no-store'
    end
  ensure
    ENV['MAPSCRIPT_SOCKET'] = previous_socket
  end

  test 'cache metrics separate successful renders, hits, failures and monitoring requests' do
    metrics = RenderCacheMetrics.new
    subscription = metrics.subscribe
    Rails.stubs(:cache).returns(ActiveSupport::Cache::MemoryStore.new)
    Rails.cache.fetch('mapwarper_news') { 'unrelated' }
    tile = "/mosaics/tile/#{@layer.id}/8/128/127.png"
    2.times do
      get "/maps/wms/#{@map.id}", params: GET_MAP
      assert_png_pixel(WEST, 64)
      get tile
      assert_response :success
    end
    get tile, params: { monitor: '123456' }
    assert_response :success
    without_renderer do
      get "/maps/tile/#{@map.id}/8/127/127.png"
      assert_response :service_unavailable
    end

    routes = metrics.snapshot.fetch(:routes)
    assert_equal [1, 1, 0], routes[:wms].values_at(:hits, :misses, :render_errors)
    assert_operator routes[:wms][:render_ms], :>, 0
    assert_equal [1, 1, 1], routes[:xyz].values_at(:hits, :misses, :render_errors)
    assert_equal [0, 1, 0], routes[:probe].values_at(:hits, :misses, :render_errors)
    assert_equal 0, metrics.snapshot[:routes][:wms][:hits]
  ensure
    ActiveSupport::Notifications.unsubscribe(subscription)
  end

  test 'a fresh Redis client serves a cached mosaic and misses after a sheet is removed' do
    url = ENV.fetch('MAPWARPER_TEST_REDIS_URL')
    type, options = ProductionCache.configuration({ 'MAPWARPER_REDIS_URL' => url })
    namespace = "render-test-#{SecureRandom.uuid}"
    stores = Array.new(2) { ActiveSupport::Cache.lookup_store(type, options.merge(namespace: namespace)) }
    path = "/mosaics/tile/#{@layer.id}/8/127/127.png"
    Rails.stubs(:cache).returns(stores.first)
    get path
    assert_png_pixel(WEST, 128)
    Rails.stubs(:cache).returns(stores.last)
    without_renderer do
      get path
      assert_png_pixel(WEST, 128)
    end
    @layer.remove_map(@map.id)
    get path
    assert_png_pixel([0], 128, bands: [4])
  ensure
    stores.first.clear if stores
  end

  test 'a second file store can serve a cached mosaic without the renderer' do
    Dir.mktmpdir do |directory|
      config = ProductionCache.configuration({ 'MAPWARPER_CACHE_STORE' => 'file' }, root: Pathname.new(directory))
      assert_equal :file_store, config.first
      path = "/mosaics/wms/#{@layer.id}"
      Rails.stubs(:cache).returns(ActiveSupport::Cache.lookup_store(*config))
      get path, params: GET_MAP
      assert_png_pixel(WEST, 64)

      Rails.stubs(:cache).returns(ActiveSupport::Cache.lookup_store(*config))
      without_renderer do
        get path, params: GET_MAP
        assert_png_pixel(WEST, 64)
      end
    end
  end

  test 're-rectification refreshes cached map and mosaic renders in the same second' do
    with_render_cache do |edit_time|
      map_wms = "/maps/wms/#{@map.id}"
      mosaic_wms = "/mosaics/wms/#{@layer.id}"
      tile = "/maps/tile/#{@map.id}/8/127/127"
      get map_wms, params: GET_MAP
      assert_png_pixel(WEST, 64)
      map_version = response.headers.fetch('MapWarper-Image-Version')
      get mosaic_wms, params: GET_MAP
      assert_png_pixel(WEST, 64)
      mosaic_version = response.headers.fetch('MapWarper-Image-Version')
      get tile
      assert_png_pixel(WEST, 128)

      tag = response.headers.fetch('ETag')
      assert_includes response.headers.fetch('Cache-Control'), 'no-cache'
      get tile, headers: { 'If-None-Match' => tag }
      assert_response :not_modified
      assert_empty response.body

      without_renderer do
        get map_wms, params: GET_MAP
        assert_png_pixel(WEST, 64)
      end

      [[0, 0, -2, 2], [32, 0, 0, 2], [0, 32, -2, -2], [32, 32, 0, -2]].each do |x, y, lon, lat|
        @map.gcps.create!(x: x, y: y, lon: lon, lat: lat)
      end
      Time.stubs(:now).returns(edit_time)
      assert @map.warp!('-rn', '', false)

      [[map_wms, map_version], [mosaic_wms, mosaic_version]].each do |path, old_version|
        get path, params: GET_MAP.merge(v: old_version)
        assert_png_pixel(ORIGINAL, 64)
        assert_includes response.headers.fetch('Cache-Control'), 'no-store'
        get path, params: GET_MAP
        current = response.headers.fetch('MapWarper-Image-Version')
        refute_equal old_version, current
        get path, params: GET_MAP.merge(v: current)
        assert_png_pixel(ORIGINAL, 64)
        assert_immutable
      end

      get map_wms, params: GET_MAP
      assert_png_pixel(ORIGINAL, 64)
      get mosaic_wms, params: GET_MAP
      assert_png_pixel(ORIGINAL, 64)
      get tile, headers: { 'If-None-Match' => tag }
      refute_equal tag, response.headers.fetch('ETag')
      assert_png_pixel(ORIGINAL, 128)
    end
  end

  test 'removing a sheet refreshes cached mosaic pixels in the same second' do
    with_render_cache do |edit_time|
      mosaic_wms = "/mosaics/wms/#{@layer.id}"
      get mosaic_wms, params: GET_MAP
      assert_png_pixel(WEST, 64)
      original_version = response.headers.fetch('MapWarper-Image-Version')

      tag = response.headers.fetch('ETag')
      assert_includes response.headers.fetch('Cache-Control'), 'no-cache'
      get mosaic_wms, params: GET_MAP, headers: { 'If-None-Match' => tag }
      assert_response :not_modified

      Time.stubs(:now).returns(edit_time)
      @layer.remove_map(@map.id)

      get mosaic_wms, params: GET_MAP, headers: { 'If-None-Match' => tag }
      assert_png_pixel([0], 64, bands: [4])
      assert_png_pixel(EAST, 192)

      version = response.headers.fetch('MapWarper-Image-Version')
      refute_equal original_version, version
      get mosaic_wms, params: GET_MAP.merge(v: version)
      assert_immutable
      assert_png_pixel([0], 64, bands: [4])

      assert_equal 1, @layer.maps.count
      last_sheet = @layer.maps.first!
      Time.stubs(:now).returns(edit_time + 0.2)
      @layer.remove_map(last_sheet.id)

      refute File.exist?(@layer.tileindex_path)
      assert_nil @layer.reload.bbox_geom
      get mosaic_wms, params: GET_MAP
      assert_response :no_content
      assert_empty response.body
    end
  end

  test 'deleting a shared map refreshes partial and empty mosaics including cached tiles' do
    admin = create(:admin)
    @map.update!(owner: admin)
    @private_layer.update_layer
    @layer.update_layer
    west = "/mosaics/tile/#{@private_layer.id}/8/127/127"
    public_wms = "/mosaics/wms/#{@layer.id}"
    with_render_cache do |edit_time|
      get west
      assert_png_pixel(WEST, 128)
      get public_wms, params: GET_MAP
      assert_png_pixel(WEST, 64)
      Time.stubs(:now).returns(edit_time)
      delete "/api/v1/maps/#{@map.id}.json", headers: {
        'X-User-Id' => admin.id.to_s, 'X-User-Token' => admin.authentication_token
      }
      assert_response :success
      refute Map.exists?(@map.id)
      assert_empty_mosaic @private_layer
      get west
      assert_response :no_content
      assert_equal [1, 1], @layer.reload.values_at(:maps_count, :rectified_maps_count)
      assert_equal [0, -2, 2, 2], @layer.bbox.split(',').map(&:to_f)
      get public_wms, params: GET_MAP
      assert_png_pixel([0], 64, bands: [4])
      assert_png_pixel(EAST, 192)
    end
  end

  test 'merging overlapping mosaics moves unique sheets and retires the source index' do
    @layer.update_layer
    @private_layer.update_layer
    assert @layer.merge(@private_layer.id)
    assert_empty_mosaic @layer
    get "/mosaics/wms/#{@layer.id}", params: GET_MAP
    assert_response :no_content
    assert_equal [2, 2], @private_layer.reload.values_at(:maps_count, :rectified_maps_count)
    get "/mosaics/wms/#{@private_layer.id}", params: GET_MAP
    assert_png_pixel(WEST, 64)
    assert_png_pixel(EAST, 192)
  ensure
    @private_layer.send(:delete_tileindex)
  end

  test 'web removal of the last warped map leaves unwarped members and no renderable layer' do
    sign_in_owner
    @private_layer.maps << Map.create!(title: 'Pending')
    @private_layer.update_layer
    put "/layers/#{@private_layer.id}/remove_map/#{@map.id}"
    assert_redirected_to layer_path(@private_layer)
    assert_equal [1, 0], @private_layer.reload.values_at(:maps_count, :rectified_maps_count)
    assert_nil @private_layer.bbox_geom
    refute File.exist?(@private_layer.tileindex_path)
    get "/mosaics/wms/#{@private_layer.id}", params: GET_MAP
    assert_response :no_content
  end

  test 'editing metadata preserves sheets while an explicitly empty selection removes them' do
    sign_in_owner
    @private_layer.update_layer
    patch layer_path(@private_layer), params: { layer: { name: 'Renamed' } }
    assert_response :success
    assert_equal [@map.id], @private_layer.reload.map_ids
    assert_select 'input[type=hidden][name="map_ids[]"][value=""]'
    patch layer_path(@private_layer), params: { layer: { name: '' }, map_ids: [''] }
    assert_equal [@map.id], @private_layer.reload.map_ids
    assert File.file?(@private_layer.tileindex_path)
    patch layer_path(@private_layer), params: { layer: { name: 'Renamed' }, map_ids: [''] }
    assert_response :success
    assert_empty_mosaic @private_layer
  end

  private

  def fetch_kml(url)
    assert_equal 'https', URI(url).scheme
    get url
    assert_response :success
    assert_equal 'application/vnd.google-earth.kml+xml', response.media_type
    doc = Nokogiri::XML(response.body, &:strict)
    assert_equal 'http://www.opengis.net/kml/2.2', doc.root.namespace.href
    doc.remove_namespaces!
    doc.xpath('//Region').each do |region|
      assert_equal %w[LatLonAltBox Lod], region.element_children.map(&:name)
    end
    doc.xpath('//Link').each do |link|
      assert_equal %w[href viewRefreshMode], link.element_children.map(&:name)
      assert_equal 'onRegion', link.at_xpath('viewRefreshMode').text
    end
    doc
  end

  def assert_kml_overlay(root, bounds, right_color)
    tile = fetch_kml(root.at_xpath('//NetworkLink/Link/href').text)
    links = tile.xpath('//NetworkLink/Link/href')
    assert_equal 4, links.size
    assert_equal '1', tile.at_xpath('//GroundOverlay/drawOrder').text
    image = tile.at_xpath('//GroundOverlay/Icon/href').text
    assert_equal 'https', URI(image).scheme
    query = Rack::Utils.parse_query(URI(image).query)
    assert_equal 'EPSG:4326', query.fetch('srs')
    assert_equal bounds, query.fetch('bbox').split(',').map(&:to_f)
    get image
    assert_png_pixel(WEST, 64)
    assert_png_pixel(right_color, 192)

    child = fetch_kml(links.last.text)
    assert_equal '2', child.at_xpath('//GroundOverlay/drawOrder').text
    get child.at_xpath('//GroundOverlay/Icon/href').text
    assert_png_pixel(right_color, 128)
    tile
  end

  def sign_in_owner
    owner = create(:admin)
    @map.update!(owner: owner)
    @private_layer.update!(user: owner)
    post user_session_path, params: { user: { email: owner.email, password: 'password' } }
    assert_response :redirect
  end

  def assert_empty_mosaic(layer)
    assert_empty layer.reload.map_ids
    assert_equal [0, 0], layer.values_at(:maps_count, :rectified_maps_count)
    assert_nil layer.bbox
    assert_nil layer.bbox_geom
    assert_empty Dir[layer.tileindex_path.sub(/\.shp\z/, '.*')]
  end

  def assert_immutable
    policy = response.headers.fetch('Cache-Control')
    %w[public max-age=31536000 immutable].each { |directive| assert_includes policy.split(/, */), directive }
    refute response.headers.key?('Set-Cookie')
  end

  def with_render_cache
    Rails.stubs(:cache).returns(ActiveSupport::Cache.lookup_store(*ProductionCache.configuration({ 'MAPWARPER_CACHE_STORE' => 'memory' })))
    cached_at = Time.utc(2025, 1, 1, 0, 0, 0, 100_000)
    Time.stubs(:now).returns(cached_at)
    @map.touch
    @layer.touch
    yield cached_at + 0.5
  end

  def without_renderer
    previous_socket = ENV['MAPSCRIPT_SOCKET']
    Dir.mktmpdir do |directory|
      ENV['MAPSCRIPT_SOCKET'] = File.join(directory, 'missing.sock')
      yield
    end
  ensure
    ENV['MAPSCRIPT_SOCKET'] = previous_socket
  end

  def write_raster(path, rgb, west, east)
    @created_files << path
    Tempfile.create(['mapwarper-test', '.ppm']) do |input|
      input.binmode
      input.write("P6\n32 32\n255\n")
      input.write(rgb.pack('C*') * (32 * 32))
      input.flush
      command = ['gdal_translate', '-q', '-of', 'GTiff', '-a_srs', 'EPSG:4326',
                 '-a_ullr', west.to_s, '2', east.to_s, '-2', input.path, path]
      run_gdal(*command)
    end
  end

  def assert_png_pixel(rgb, x, bands: [1, 2, 3])
    assert_response :success
    assert_equal 'image/png', response.content_type
    assert response.body.b.start_with?("\x89PNG\r\n\x1a\n".b)

    Tempfile.create(['mapwarper-response', '.png']) do |image|
      image.binmode
      image.write(response.body)
      image.flush
      band_options = bands.flat_map { |band| ['-b', band.to_s] }
      output = run_gdal('gdallocationinfo', '-valonly', *band_options,
                        image.path, x.to_s, '128')
      assert_equal rgb, output.lines.map { |value| Integer(value) }
    end
  end

  def run_gdal(*command)
    output, error, status = Open3.capture3(*command)
    assert status.success?, "#{command.first} failed: #{error}"
    output
  end
end
