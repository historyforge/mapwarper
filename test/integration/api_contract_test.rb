require 'test_helper'

class ApiContractTest < ActionDispatch::IntegrationTest
  test 'the public API guide renders from the packaged Markdown' do
    get '/api/v1'

    assert_response :success
    assert_equal 'text/html', response.media_type
    assert_select '#warper-maindiv h1', text: 'MapWarper API v1'
    assert_select '#warper-maindiv pre code', text: /maps\.json/
    links = assert_select '#warper-maindiv a[href^="#"]'
    links.each { |link| assert_select link['href'], count: 1 }
  end

  test 'an existing legacy account can sign in and its password is upgraded' do
    user = create(:user)
    legacy_hash = "{SHA}W6ph5Mm5Pz8GgiULbPgzG37mj9g=\n" # Historical encoding of the synthetic password "password".
    user.update_column(:encrypted_password, legacy_hash)

    post user_session_path, params: { user: { email: user.email, password: 'password' } }

    assert_response :redirect
    get new_map_path
    assert_response :success
    refute_equal legacy_hash, user.reload.encrypted_password
    assert BCrypt::Password.new(user.encrypted_password).is_password?('password')
  end

  test 'map JSON includes a usable WMS and tile URL' do
    map = create(:warped_map)
    host! 'maps.example.test'
    https!

    get "/api/v1/maps/#{map.id}.json"

    assert_response :success
    data = JSON.parse(response.body).fetch('data')
    assert_equal map.id.to_s, data.fetch('id')
    links = data.fetch('links')
    wms = URI.parse(links.fetch('wms'))
    assert_equal 'https', wms.scheme
    assert_equal 'maps.example.test', wms.host
    assert_equal "/maps/wms/#{map.id}", wms.path
    assert_equal "https://maps.example.test/maps/tile/#{map.id}/{z}/{x}/{y}.png", links.fetch('tiles')
    assert_equal "/uploads/#{map.id}/thumb/100x70map.png", links.fetch('thumb')
  end

  test 'only rectified resources advertise imagery in the API' do
    host! 'maps.example.test'
    map = create(:available_map)
    layer = create(:layer, is_visible: true)
    layer.maps << map
    layer.update_counts
    get api_v1_map_path(map, format: :json)
    assert_response :success
    links = JSON.parse(response.body).fetch('data').fetch('links')
    assert links.key?('gcps_csv')
    assert_empty links.keys & %w[tiles wms geotiff png aux_xml kml]

    get api_v1_layer_path(layer, format: :json)
    assert_response :success
    assert_empty JSON.parse(response.body).fetch('data').fetch('links').keys & %w[tiles wms kml]

    map.update!(status: :warped)
    layer.update_counts
    get api_v1_layer_path(layer, format: :json)
    links = JSON.parse(response.body).fetch('data').fetch('links')
    assert_equal "/mosaics/tile/#{layer.id}/{z}/{x}/{y}.png", links.fetch('tiles').delete_prefix(request.base_url)
    assert_includes links.fetch('wms'), 'GetCapabilities'
    assert_includes links.fetch('kml'), "/layers/#{layer.id}.kml"
  end

  test 'API token headers authenticate an administrator and enforce roles' do
    admin = create(:admin)
    user = create(:user)

    admin_session = open_session
    admin_session.get '/api/v1/users.json', headers: token_headers(admin)
    assert_equal 200, admin_session.response.status
    users = JSON.parse(admin_session.response.body).fetch('data')
    assert_includes users.map { |record| record.fetch('id') }, admin.id.to_s

    user_session = open_session
    user_session.get '/api/v1/users.json', headers: token_headers(user)
    assert_equal 401, user_session.response.status

    invalid_session = open_session
    invalid_session.get '/api/v1/users.json', headers: token_headers(admin).merge('X-User-Token' => 'incorrect')
    assert_equal 401, invalid_session.response.status
  end

  test 'token query parameters authenticate for one request' do
    admin = create(:admin)
    get '/api/v1/users.json', params: { user_id: admin.id, user_token: admin.authentication_token }
    assert_response :success

    get '/api/v1/users.json'
    assert_response :unauthorized
  end

  test 'API sign-in and sign-out rotate the token' do
    admin = create(:admin)
    old_headers = token_headers(admin)

    post '/api/v1/auth/sign_in.json', params: { user: { email: admin.email, password: 'password' } }, as: :json
    assert_response :success
    token = JSON.parse(response.body).fetch('meta').fetch('auth_token')
    assert_equal admin.reload.authentication_token, token
    refute_equal old_headers.fetch('X-User-Token'), token

    client = open_session
    client.get '/api/v1/users.json', headers: old_headers
    assert_equal 401, client.response.status

    new_headers = token_headers(admin)
    client.get '/api/v1/auth/validate_token.json', headers: new_headers
    assert_equal 200, client.response.status
    assert_equal token, JSON.parse(client.response.body).fetch('meta').fetch('auth_token')

    client.delete '/api/v1/auth/sign_out.json', params: { user_id: admin.id, user_token: token }, as: :json
    assert_equal 200, client.response.status
    refute_equal token, admin.reload.authentication_token

    client.get '/api/v1/users.json', headers: new_headers
    assert_equal 401, client.response.status
  end

  private

  def token_headers(user)
    { 'X-User-Id' => user.id.to_s, 'X-User-Token' => user.authentication_token }
  end
end
