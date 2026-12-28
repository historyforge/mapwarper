require 'test_helper'

class RoutingErrorsTest < ActionDispatch::IntegrationTest
  test 'unmatched requests return normal 404 responses without a routing exception' do
    output = StringIO.new
    logger = ActiveSupport::Logger.new(output)
    Rails.logger.broadcast_to(logger)
    get '/maps/228/Library%20of%20Congress'
    assert_response :not_found
    assert_equal File.read(Rails.public_path.join('404.html')), response.body
    assert_nil request.env['action_dispatch.exception']
    refute_includes response.headers, 'X-Cascade'

    post '/mcp', as: :json, params: {}
    assert_response :not_found
    assert_equal({ 'status' => 404, 'error' => 'Not Found' }, response.parsed_body)
    assert_nil request.env['action_dispatch.exception']

    head '/unlisted'
    assert_response :not_found
    assert_empty response.body
    options '/unlisted'
    assert_response :not_found
    delete '/unlisted'
    assert_response :not_found

    assert_equal 5, output.string.scan('Completed 404 Not Found (unmatched route)').length
    refute_includes output.string, 'ActionController::RoutingError'
  ensure
    Rails.logger.stop_broadcasting_to(logger)
  end

  test 'missing map and mosaic imagery and exports return 404 without format exceptions' do
    %w[/maps/99999.kml /layers/99999.kml /maps/99999/gcps.csv
       /maps/tile/99999/1/0/0 /mosaics/tile/99999/1/0/0
       /maps/tile/99999/1/0/0.png /mosaics/tile/99999/1/0/0.png].each do |path|
      get path
      assert_response :not_found, path
      assert_nil request.env['action_dispatch.exception']
      assert_empty response.body
    end
  end

  test 'missing WMS targets return 404 regardless of image format or browser Accept header' do
    image = { service: 'WMS', version: '1.1.1', request: 'GetMap', format: 'image/png',
              layers: 'image', srs: 'EPSG:3857', bbox: '1,2,3,4', width: 256, height: 256 }
    [wms_map_path(99999), wms_layer_path(99999)].each do |path|
      [{ service: 'WMS', request: 'GetCapabilities' }, image, image.transform_keys { |k| k.to_s.upcase }].each do |query|
        get path, params: query, headers: { 'Accept' => 'text/html,image/png,*/*' }
        assert_response :not_found, path
        assert_nil request.env['action_dispatch.exception']
        assert_empty response.body
      end
    end
  end

  test 'missing map and mosaic pages retain HTML redirects and JSON errors' do
    { map_path(99999) => maps_path, layer_path(99999) => layers_path }.each do |path, index|
      get path
      assert_redirected_to index
      get "#{path}.json"
      assert_response :not_found
      assert_equal({ 'stat' => 'not found', 'items' => [] }, response.parsed_body)
    end
  end

  test 'textual sources are visible without generating relative links on lists and details' do
    map = create(:available_map, source_uri: 'Library of Congress')
    layer = create(:layer_with_maps, source_uri: '1933')
    { maps_path => map.source_uri, map_path(map) => map.source_uri,
      layers_path => layer.source_uri, layer_path(layer) => layer.source_uri }.each do |path, label|
      get path
      assert_response :success
      assert_includes css_select('body').first.text, "Source / Biblio Ref — #{label}"
      assert_select 'a[href=?]', label, count: 0
    end
  end

  test 'absolute HTTP sources stay clickable and non-web sources are escaped' do
    map = create(:available_map, source_uri: 'https://example.org/catalog?id=10&lang=en')
    layer = create(:layer_with_maps, source_uri: 'http://example.org/atlas of cities')
    [map, layer].each do |record|
      get polymorphic_path(record)
      assert_response :success
      assert_select 'a[href=?]', record.source_uri
    end
    ['javascript:alert(1)', '//example.org/path', '<em>Archive</em>', 'https://'].each do |text|
      map.update!(source_uri: text)
      get map_path(map)
      assert_response :success
      assert_includes css_select('body').first.text, text
      assert_select 'a[href=?]', text, count: 0
    end
  end
end
