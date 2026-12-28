require 'test_helper'

class SignInRecoveryTest < ActionDispatch::IntegrationTest
  setup do
    @previous_protection = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
  end

  teardown do
    ActionController::Base.allow_forgery_protection = @previous_protection
  end

  test 'a stale sign-in form is rejected and a fresh submission retains the upload destination' do
    user = create(:user)
    credentials = { email: user.email, password: user.password }
    get new_user_session_path
    stale = sign_in_token
    reset!

    get new_map_path
    assert_redirected_to new_user_session_path
    follow_redirect!
    post user_session_path, params: { user: credentials, authenticity_token: stale }
    assert_response :see_other
    assert_redirected_to new_user_session_path
    follow_redirect!
    assert_response :success
    assert_select '#alert', text: 'Your sign-in form has expired. Please sign in again.'
    assert_select '#user_email[value]:not([value=""])', count: 0
    assert_select '#user_password[value]:not([value=""])', count: 0
    assert_not request.env['warden'].authenticated?(:user)

    post user_session_path, params: { user: credentials, authenticity_token: sign_in_token }
    assert_redirected_to new_map_path
    follow_redirect!
    assert_response :success
    assert_select '#map_title'
  end

  test 'sign-in recovery keeps the requested language' do
    post user_session_path(locale: :nl)
    assert_response :see_other
    assert_redirected_to new_user_session_path(locale: :nl)
    follow_redirect!
    assert_select '#alert', text: 'Het inlogformulier is verlopen. Log opnieuw in.'
  end

  test 'a rejected sign-out does not trigger sign-in recovery' do
    user = create(:user)
    get new_user_session_path
    post user_session_path, params: { authenticity_token: sign_in_token,
                                      user: { email: user.email, password: user.password } }
    assert request.env['warden'].authenticated?(:user)
    delete destroy_user_session_path
    assert_response 422
  end

  test 'a rejected non-HTML sign-in does not redirect' do
    post user_session_path(format: :xml)
    assert_response 422
  end

  private

  def sign_in_token
    css_select('form#new_user input[name="authenticity_token"]').sole['value']
  end
end
