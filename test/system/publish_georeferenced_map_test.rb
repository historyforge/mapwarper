require 'test_helper'
require 'action_dispatch/system_test_case'
require 'capybara/rails'
require 'selenium-webdriver'
require 'tempfile'
require 'uri'

Capybara.app = Rack::Static.new(Rails.application, urls: ['/uploads'], root: TEST_PUBLIC_DIR)

Capybara.register_driver :mapwarper_chrome do |app|
  options = Selenium::WebDriver::Chrome::Options.new
  options.add_argument('--headless')
  options.add_argument('--window-size=1400,1000')
  options.add_argument('--disable-dev-shm-usage')
  # WebMock covers Ruby requests only. Keep the browser on local resources too,
  # so third-party fonts and basemaps cannot block navigation in isolated CI.
  options.add_argument('--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1, EXCLUDE localhost')
  options.add_argument('--no-sandbox') if ENV['MAPWARPER_CHROME_NO_SANDBOX'] == '1'
  Capybara::Selenium::Driver.new(app, browser: :chrome, options: options)
end

class PublishGeoreferencedMapTest < ActionDispatch::SystemTestCase
  driven_by :mapwarper_chrome

  setup do
    # The browser driver and the renderer are both real, local test dependencies.
    WebMock.disable_net_connect!(allow_localhost: true, allow: LOCAL_RENDER_REQUEST)
    @previous_forgery_protection = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
  end

  teardown do
    ActionController::Base.allow_forgery_protection = @previous_forgery_protection
  end

  def after_teardown
    super
  ensure
    page.driver.quit
    WebMock.disable_net_connect!
  end

  test 'a stale sign-in tab recovers and returns to the current upload destination' do
    user = create(:user)
    visit new_user_session_path
    assert_selector 'form#new_user'

    # Keep the original form open while a new session requests the upload page.
    page.driver.browser.manage.delete_all_cookies
    other_tab = open_new_window
    within_window(other_tab) do
      visit new_map_path
      assert_current_path new_user_session_path
    end
    other_tab.close

    fill_in 'user_email', with: user.email
    fill_in 'user_password', with: user.password
    find('form#new_user input[type=submit]').click
    assert_selector '#alert', text: 'Your sign-in form has expired. Please sign in again.'
    assert_current_path new_user_session_path
    assert_field 'user_password', with: ''

    fill_in 'user_email', with: user.email
    fill_in 'user_password', with: user.password
    find('form#new_user input[type=submit]').click
    assert_current_path new_map_path
    assert_field 'map_title'
  end

  test 'the clipping editor can submit and reload a polygon before control points exist' do
    map = upload_scan
    visit clip_map_path(map)
    assert_selector '#clipmap .olMapViewport'
    page.execute_script(<<~JS)
      const points = [[20,10], [80,10], [80,45], [20,45]].map(([x,y]) => new OpenLayers.Geometry.Point(x,y));
      const ring = new OpenLayers.Geometry.LinearRing(points);
      vectors.addFeatures([new OpenLayers.Feature.Vector(new OpenLayers.Geometry.Polygon([ring]))]);
    JS
    find('#clip_form2 input[type=submit]').click
    assert_selector '#maskresult', text: 'Map masked.'
    assert_equal [20, 60], map.reload.applied_mask.fetch('coordinates').dig(0, 0, 0)
    visit clip_map_path(map)
    assert_selector '#clipmap svg path[id*="Polygon"]'
    assert_equal [20, 10], page.evaluate_script('((p) => [p.x, p.y])(vectors.features[0].geometry.components[0].components[0])')
    find('#clip_form2 input[type=submit]').click
    assert_selector '#maskresult', text: 'Map masked.'
  end

  test 'an administrator can place control points and publish a mosaic for a WMS consumer' do
    map = upload_scan

    visit warp_map_path(map)
    find('#from_map [title^="Add Control Point"]').click
    open_panel 'controlPointLink', '#gcp_table_div'

    points = [
      [25, 20, -76.507, 42.450],
      [75, 20, -76.493, 42.450],
      [25, 50, -76.507, 42.440],
      [75, 50, -76.493, 42.440]
    ]
    points.each_with_index do |(x, y, lon, lat), index|
      click_map_position('from_map', x, map.height - y)
      click_map_position('to_map', lon, lat)
      find('#GcpButton:enabled').click
      assert_selector '#gcp_list tr', count: index + 1
    end

    visit warp_map_path(map)
    open_panel 'controlPointLink', '#gcp_table_div'
    assert_selector '#gcp_list tr', count: 4
    map.gcps.order(:id).zip(points).each do |point, (x, y, lon, lat)|
      assert_in_delta x, point.x, 0.5
      assert_in_delta y, point.y, 0.5
      # Browser clicks resolve to screen pixels. At zoom 15 this allows about five pixels.
      assert_in_delta lon, point.lon, 0.00022
      assert_in_delta lat, point.lat, 0.00022
    end

    open_panel 'advancedLink', '#advanced_form_options'
    find('select[name="transform_options"] option[value="p3"]').select_option
    find('#warp_button').click
    assert_selector '#gcp_notice', text: 'This transformation needs at least 10 control points. Add 6 more.'
    assert_equal :available, map.reload.status
    assert_not File.exist?(map.warped_filename)

    find('select[name="transform_options"] option[value="auto"]').select_option
    find('#warp_button').click
    assert_text 'Map rectified.', wait: 20

    assert_equal :warped, map.reload.status
    assert File.file?(map.warped_filename)
    assert map.bbox.present?
    editor_url = page.evaluate_script('warped_layer.url')
    assert_match %r{/maps/wms/#{map.id}\?v=[0-9a-f]+}, editor_url
    visit warped_map_path(map)
    assert_viewer_tile('#warpedmap', tile_map_base_path(map), URI(editor_url).query)

    # Rectify again with Preview already loaded in a cached AJAX tab.
    within('#wooTabs') { click_link 'Rectify', exact: true }
    find('#warp_button').click
    assert_text 'Map rectified.', wait: 20
    refreshed = page.evaluate_script('warped_layer.url')
    refute_equal editor_url, refreshed
    within('#wooTabs') { click_link 'Preview', exact: true }
    assert_viewer_tile('#warpedmap', tile_map_base_path(map), URI(refreshed).query)

    visit map_path(map)
    accept_confirm { click_link 'Publish', exact: true }
    assert_link 'UnPublish', exact: true
    assert_equal :published, map.reload.status

    visit export_map_path(map)
    assert_link 'Download rectified GeoTiff'
    assert_kml_export(map.title)
    assert_josm_copy(wms_map_path(map))
    template = assert_tile_copy(tile_map_base_path(map))
    # The tile at z=14/x=4710/y=6054 covers the center of the control points.
    map_tile = template.sub('{z}', '14').sub('{x}', '4710').sub('{y}', '6054')
    assert_anonymous_raster(map_tile)

    visit new_layer_path
    fill_in 'layer_name', with: 'Ithaca mosaic'
    find('label', text: map.title).click
    click_button 'Create'

    assert_selector '.layer_title', text: 'Ithaca mosaic'
    mosaic = Layer.find_by!(name: 'Ithaca mosaic')
    assert_equal [map.id], mosaic.map_ids
    assert_equal 1, mosaic.rectified_maps_count
    assert mosaic.is_visible?
    assert_viewer_tile('#map', tile_layer_base_path(mosaic), nil)

    within('#wooTabs') { click_link 'Export', exact: true }
    assert_kml_export(mosaic.name)
    assert_josm_copy(wms_layer_path(mosaic))
    assert_tile_copy(tile_layer_base_path(mosaic))
    capabilities_url = find_link('WMS Capabilities URL')[:href]
    assert_anonymous_mosaic_wms(capabilities_url, mosaic.name)

    # A second editor moves the scan east, outside the tile cached by Chrome.
    tile = "/mosaics/tile/#{mosaic.id}/14/4710/6054.png"
    assert_anonymous_raster(tile)
    map.gcps.each { |point| point.update!(lon: point.lon + 1) }
    assert map.reload.warp!('-rn', '', false)
    assert_equal 0, anonymous_raster(tile).fetch('visiblePixels')
    assert_equal 0, anonymous_raster(map_tile).fetch('visiblePixels')
  end

  test 'an administrator can import control points from a CSV' do
    map = upload_scan
    visit warp_map_path(map)
    open_panel 'controlPointLink', '#gcp_table_div'
    upload_control_points
    assert_current_path map_path(map), ignore_query: true

    visit warp_map_path(map)
    open_panel 'controlPointLink', '#gcp_table_div'
    assert_selector '#gcp_list tr', count: 4
    assert_equal %w[Northeast Northwest Southeast Southwest], map.gcps.order(:name).pluck(:name)
  end

  test 'switching languages updates the control point tools in both map panes' do
    map = upload_scan
    visit warp_map_path(map)
    assert_selector '#from_map [title^="Add Control Point"]'

    %i[nl ja ca en].each do |locale|
      find('.selected-locale').hover
      find('.selective-locale', text: /\(#{locale}\)/i).click
      assert_selector '.selected-locale', text: /\(#{locale}\)/i
      title = I18n.t!('js.warp.add_gcp', locale: locale)
      assert_selector "#from_map [title='#{title}']"
      assert_selector "#to_map [title='#{title}']"
    end
  end

  test 'mosaic outlines cover every visible rectified sheet across page boundaries' do
    layer = create(:layer_with_warped_maps, is_visible: true)
    expected = layer.map_ids
    100.times do |n|
      sheet = create(:warped_map, filename: "sheet#{n}.tif", upload_file_name: "sheet#{n}.png",
                     title: "Sheet <#{n}>", status: n == 99 ? :published : :warped)
      layer.maps << sheet
      expected << sheet.id
    end
    layer.maps << create(:warped_map, upload_file_name: 'private.png', public: false)
    layer.maps << create(:available_map, upload_file_name: 'unrectified.png')
    layer.update_counts

    visit layer_path(layer)
    toggle = find('#view-maps-index-link a')
    toggle.click
    assert_selector '#map svg path', count: expected.size, visible: :all
    assert_equal expected.sort, page.evaluate_script('mapIndexLayer.features.map(f => f.mapId)').sort
    toggle.click
    toggle.click
    assert_selector '#map svg path', count: expected.size, visible: :all
    assert_equal expected.size, page.evaluate_script('mapIndexLayer.features.length')
    all('#map svg path', count: expected.size).last.click
    assert_selector '#layermap-popup-title', text: 'Sheet <99>'
    assert_link 'Sheet <99>', href: map_path(expected.last)
  end

  test 'a missing sheet extent reports the affected map without publishing partial outlines' do
    layer = create(:layer_with_warped_maps, is_visible: true)
    incomplete = create(:warped_map, upload_file_name: 'incomplete.png', bbox: nil, bbox_geom: nil)
    layer.maps << incomplete
    layer.update_counts

    visit layer_path(layer)
    assert_selector '#view-maps-index-link[role=alert]', text: "Map #{incomplete.id}"
    assert_no_selector '#view-maps-index-link a'
    assert_equal 0, page.evaluate_script('mapIndexLayer.features.length')
  end

  private

  # During the slide, controls inside and below the panel are already visible
  # but their screen positions are still changing.
  def open_panel(link, selector)
    click_link link
    assert_selector(selector, visible: true) do |panel|
      panel.evaluate_script('!jQuery(this).is(":animated")')
    end
  end

  def upload_scan
    publisher = create(:admin)
    title = 'Ithaca town map'
    visit new_map_path
    assert_current_path new_user_session_path
    fill_in 'user_email', with: publisher.email
    fill_in 'user_password', with: publisher.password
    find('form#new_user input[type=submit]').click

    assert_current_path new_map_path
    fill_in 'map_title', with: title
    fill_in 'map_metadata_lat', with: '42.445'
    fill_in 'map_metadata_lon', with: '-76.5'
    attach_file 'map_upload', Rails.root.join('test/fixtures/data/100x70map.png')
    click_button 'Create'

    assert_selector '.maplist_title', text: title
    map = Map.find_by!(title: title)
    assert_equal publisher.id, map.owner_id
    assert_equal :available, map.status
    audit = map.audits.find_by!(action: 'create')
    assert_equal BigDecimal('42.445'), audit.audited_changes.fetch('metadata_lat')
    assert_equal BigDecimal('-76.5'), audit.audited_changes.fetch('metadata_lon')
    thumbnail = find("img[src^='/uploads/#{map.id}/thumb/']")
    assert page.evaluate_async_script(<<~JS, thumbnail), 'Uploaded thumbnail could not be loaded'
      const [image, done] = arguments;
      image.decode().then(() => done(image.naturalWidth > 0), () => done(false));
    JS
    map
  end

  def click_map_position(pane, horizontal, vertical)
    viewport = find("##{pane} .olMapViewport")
    page.scroll_to(viewport, align: :center)
    # Use the current viewport to locate each click. Selenium sends the mouse events.
    x, y = page.evaluate_script(<<~JS, pane, horizontal, vertical)
      (function(pane, horizontal, vertical) {
        const point = new OpenLayers.LonLat(horizontal, vertical);
        const map = window[pane];
        const location = pane === 'to_map' ? lonLatToMercator(point) : point;
        const pixel = map.getViewPortPxFromLonLat(location);
        const size = map.getSize();
        return [Math.round(pixel.x - size.w / 2), Math.round(pixel.y - size.h / 2)];
      })(...arguments)
    JS
    viewport.click(x: x, y: y, offset: :center)
  end

  def assert_kml_export(title)
    url = find_link('Download KML file')[:href]
    result = page.evaluate_async_script(<<~JS, url)
      const [url, done] = arguments;
      async function readKml(href) {
        const response = await fetch(href, { credentials: 'omit' });
        if (!response.ok) throw new Error(response.status + ' ' + href);
        return new DOMParser().parseFromString(await response.text(), 'application/xml');
      }
      readKml(url).then(async root => {
        const tile = await readKml(root.querySelector('NetworkLink > Link > href').textContent);
        done({
          title: root.querySelector('Document > name').textContent,
          image: tile.querySelector('GroundOverlay > Icon > href').textContent
        });
      }).catch(error => done({ fetchError: String(error) }));
    JS
    assert_equal title, result['title'], result.inspect
    assert_anonymous_raster(result.fetch('image'))
  end

  def assert_josm_copy(endpoint)
    within('.export-tab-container') do
      field = find_field('JOSM WMS template')
      assert_includes field.value, "#{endpoint}?"
      assert_template_copy(field)
    end
  end

  def assert_tile_copy(endpoint)
    expected = "#{URI(page.current_url).origin}#{endpoint}/{z}/{x}/{y}.png"
    within('.export-tab-container') do
      field = find_field('Tiles (Google/OSM scheme)')
      assert_equal expected, field.value
      assert_template_copy(field)
    end
    find('#export_button').click
    within('#export_window') do
      field = find_field('Tiles (Google/OSM scheme)')
      assert_equal expected, field.value
      assert_template_copy(field)
    end
    find('#close_export_window').click
    expected
  end

  def assert_template_copy(field)
    within(field.find(:xpath, 'ancestor::li[1]')) do
      click_button 'Copy template'
      assert_selector '[role="status"]', text: 'Template copied.'
    end
    # Paste from the real browser clipboard, including on the AJAX-loaded mosaic tab.
    page.execute_script("document.body.appendChild(document.createElement('textarea')).id = 'paste-check'")
    target = page.document.find('#paste-check')
    target.send_keys([:control, 'v'])
    assert_equal field.value, target.value
    page.execute_script('arguments[0].remove()', target)
  end

  def assert_anonymous_mosaic_wms(capabilities_url, title)
    capabilities = page.evaluate_async_script(<<~JS, capabilities_url)
      const [url, done] = arguments;
      fetch(url, { credentials: 'omit' }).then(async response => {
        const xml = new DOMParser().parseFromString(await response.text(), 'text/xml');
        const layer = xml.querySelector('Capability > Layer > Layer');
        done({
          httpStatus: response.status,
          version: xml.documentElement.getAttribute('version'),
          layerName: layer && layer.querySelector('Name').textContent,
          title: layer && layer.querySelector('Title').textContent
        });
      }).catch(error => done({ fetchError: String(error) }));
    JS
    assert_equal 200, capabilities['httpStatus'], capabilities.inspect
    assert_equal '1.1.1', capabilities['version']
    assert_equal title, capabilities['title']
    assert capabilities['layerName'].present?

    url = URI.parse(capabilities_url)
    url.query = URI.encode_www_form(
      SERVICE: 'WMS', REQUEST: 'GetMap', VERSION: capabilities['version'],
      LAYERS: capabilities['layerName'], STYLES: '', SRS: 'EPSG:4326',
      BBOX: '-76.509,42.439,-76.491,42.451', WIDTH: 256, HEIGHT: 256,
      FORMAT: 'image/png', TRANSPARENT: 'TRUE'
    )
    assert_anonymous_raster(url.to_s)
  end

  def upload_control_points
    Tempfile.create(['ithaca-points', '.csv']) do |file|
      file.write(<<~CSV)
        x,y,lon,lat,name
        10,10,-76.52,42.46,Northwest
        90,10,-76.48,42.46,Northeast
        10,60,-76.52,42.43,Southwest
        90,60,-76.48,42.43,Southeast
      CSV
      file.flush
      attach_file 'file', file.path
      find('#upload-csv-button').click
      assert_current_path(%r{\A/maps/\d+\z}, ignore_query: true)
    end
  end

  def assert_viewer_tile(container, base, query)
    assert_selector %Q(#{container} img[src*="#{base}/"][src*=".png?v="]), visible: :all do |image|
      url = URI(image[:src])
      url.path.start_with?("#{base}/") && (query ? url.query == query : url.query.match?(/\Av=[0-9a-f]+\z/)) &&
        image.evaluate_script('this.complete && this.naturalWidth === 256')
    end
  end

  def assert_anonymous_raster(path)
    result = anonymous_raster(path)
    assert_operator result['visiblePixels'], :>, 1000
    assert_operator result['colors'], :>, 10
  end

  def anonymous_raster(path)
    result = page.evaluate_async_script(<<~JS, path)
      const [url, done] = arguments;
      fetch(url, { credentials: 'omit' }).then(async response => {
        if (!response.ok) return done({ httpStatus: response.status });

        const image = await createImageBitmap(await response.blob());
        const canvas = document.createElement('canvas');
        canvas.width = image.width;
        canvas.height = image.height;
        const context = canvas.getContext('2d');
        context.drawImage(image, 0, 0);

        const rgba = context.getImageData(0, 0, image.width, image.height).data;
        const colors = new Set();
        let visiblePixels = 0;
        for (let i = 0; i < rgba.length; i += 4) {
          if (rgba[i + 3] !== 0) {
            visiblePixels++;
            colors.add(rgba[i] + 256 * rgba[i + 1] + 65536 * rgba[i + 2]);
          }
        }
        done({
          httpStatus: response.status,
          type: response.headers.get('content-type'),
          width: image.width,
          height: image.height,
          visiblePixels,
          colors: colors.size
        });
      }).catch(error => done({ fetchError: String(error) }));
    JS

    assert_equal 200, result['httpStatus'], result.inspect
    assert_equal 'image/png', result['type']
    assert_equal [256, 256], result.values_at('width', 'height')
    result
  end
end
