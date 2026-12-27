require 'test_helper'

class FeatureFlagsTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @config = APP_CONFIG.dup
  end

  teardown do
    APP_CONFIG.replace(@config)
  end

  test 'existing installations without feature keys keep their links and routes' do
    %w[public_signup_enabled comments_enabled groups_enabled].each { |key| APP_CONFIG.delete(key) }
    get new_user_session_path
    assert_select 'a[href=?]', new_user_registration_path
    get groups_path
    assert_response :success
    sign_in create(:admin)
    layer = create(:layer)
    get layer_path(layer)
    assert_select 'a[href=?]', comments_layer_path(layer)
    assert_select 'a[href=?]', comments_path
  end

  test 'closing registration hides signup and blocks account creation while retaining account settings' do
    APP_CONFIG['public_signup_enabled'] = false
    get new_user_session_path
    assert_response :success
    assert_select 'a[href=?]', new_user_registration_path, count: 0
    get new_user_registration_path
    assert_response :not_found
    assert_no_difference 'User.count' do
      post user_registration_path, params: { user: { login: 'visitor', email: 'visitor@example.org',
        password: 'secret123', password_confirmation: 'secret123' } }
      assert_response :not_found
    end
    get new_user_password_path
    assert_response :success
    get new_user_confirmation_path
    assert_response :success
    sign_in create(:admin)
    get edit_user_registration_path
    assert_response :success
    get groups_path
    assert_response :success
  end

  test 'closing signup allows returning OAuth accounts only' do
    previous_mode = OmniAuth.config.test_mode
    previous_auth = OmniAuth.config.mock_auth[:github]
    assert_equal '/u/auth', OmniAuth.config.path_prefix
    OmniAuth.config.test_mode = true
    OmniAuth.config.mock_auth[:github] = OmniAuth::AuthHash.new(
      provider: 'github', uid: '7654', info: { nickname: 'ghvisitor', name: 'Visitor' }
    )
    APP_CONFIG['public_signup_enabled'] = false
    assert_no_difference 'User.count' do
      get '/u/auth/github/callback'
      assert_response :forbidden
    end
    APP_CONFIG['public_signup_enabled'] = true
    assert_difference 'User.count', 1 do
      get '/u/auth/github/callback'
      assert_response :redirect
    end
    user = User.find_by!(provider: 'github', uid: '7654')
    sign_out user
    get edit_user_registration_path
    assert_redirected_to new_user_session_path
    APP_CONFIG['public_signup_enabled'] = false
    get '/u/auth/github/callback'
    assert_response :redirect
    get edit_user_registration_path
    assert_response :success
    assert_select 'a[href=?]', user_path(user)
  ensure
    OmniAuth.config.test_mode = previous_mode
    OmniAuth.config.mock_auth[:github] = previous_auth
  end

  test 'disabling groups closes all membership routes independently of signup and comments' do
    APP_CONFIG['groups_enabled'] = false
    get new_user_registration_path
    assert_response :success
    sign_in create(:admin)
    [groups_path, new_group_path, group_path(1), new_group_user_path(1), group_users_path(1), group_maps_path(1)].each do |path|
      get path
      assert_response :not_found
    end
    post groups_path
    assert_response :not_found
    delete destroy_group_user_path(1, 2)
    assert_response :not_found
    get comments_map_path(create(:available_map))
    assert_response :success
  end

  test 'disabling comments hides tabs and moderation and closes read and write routes' do
    sign_in create(:admin)
    map = create(:available_map)
    layer = create(:layer)
    APP_CONFIG['comments_enabled'] = false
    { map_path(map) => comments_map_path(map), layer_path(layer) => comments_layer_path(layer) }.each do |page, comments|
      get page
      assert_response :success
      assert_select 'a[href=?]', comments, count: 0
      assert_select 'a[href=?]', comments_path, count: 0
      get comments
      assert_response :not_found
    end
    get comments_path
    assert_response :not_found
    post comments_path
    assert_response :not_found
    delete comment_path(1)
    assert_response :not_found
  end
end
