require 'test_helper'

class OmniauthRequestTest < ActionDispatch::IntegrationTest
  setup do
    host! ENV.fetch('BASE_URL')
    https!
    @github = Devise.omniauth_configs.fetch(:github).strategy
    @client_id = @github.client_id
    @github.client_id = 'mapwarper-test'
    @protection = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
  end

  teardown do
    @github.client_id = @client_id
    ActionController::Base.allow_forgery_protection = @protection
  end

  test 'GitHub sign-in starts with a CSRF-protected POST' do
    get new_user_session_path
    token = css_select('meta[name="csrf-token"]').sole['content']
    post '/u/auth/github', params: { authenticity_token: token }
    assert_response :redirect
    target = URI(response.location)
    assert_equal 'https', target.scheme
    assert_equal 'github.com', target.host
    assert_equal '/login/oauth/authorize', target.path
    query = Rack::Utils.parse_query(target.query)
    assert_equal 'mapwarper-test', query.fetch('client_id')
    assert_equal 'https://maps.example.test/u/auth/github/callback', query.fetch('redirect_uri')
    assert_predicate query.fetch('state'), :present?
  end

  test 'a request on another host cannot supply the OAuth callback URL' do
    host! 'other.example.test'
    get new_user_session_path
    token = css_select('meta[name="csrf-token"]').sole['content']
    post '/u/auth/github', params: { authenticity_token: token }
    assert_redirected_to new_user_session_url
    assert_equal :invalid_host, request.env.fetch('omniauth.error.type')
  end

  test 'a POST without a CSRF token cannot start GitHub sign-in' do
    post '/u/auth/github'
    assert_response :unprocessable_content
  end
end
