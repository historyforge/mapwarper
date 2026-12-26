require 'test_helper'

class ApiContractTest < ActionDispatch::IntegrationTest
  test 'map JSON includes a usable WMS and tile URL' do
    map = create(:available_map)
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

  private

  def token_headers(user)
    { 'X-User-Id' => user.id.to_s, 'X-User-Token' => user.authentication_token }
  end
end
