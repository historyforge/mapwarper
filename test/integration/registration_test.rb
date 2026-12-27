require 'test_helper'

class RegistrationTest < ActionDispatch::IntegrationTest
  test 'visitors can correct registration errors and register for confirmation' do
    get new_user_session_path
    assert_select 'a[href=?]', new_user_registration_path
    get new_user_registration_path
    assert_response :success
    attributes = { login: 'visitor', email: 'visitor@example.org', password: 'secret123', password_confirmation: 'secret123' }
    assert_no_difference 'User.count' do
      post user_registration_path, params: { user: attributes.merge(email: '') }
      assert_select '#error_explanation li', /Email/
    end
    assert_difference 'User.count', 1 do
      post user_registration_path, params: { user: attributes }
      assert_response :redirect
    end
    user = User.find_by!(email: attributes[:email])
    assert_equal 'visitor', user.login
    assert_not user.confirmed?
    assert_predicate user.confirmation_token, :present?
  end
end
