require 'test_helper'

class AuthenticationNavigationTest < ActionDispatch::IntegrationTest
  test 'language links reopen the recovery form after a validation error' do
    post user_password_path, params: { user: { email: '' } }
    assert_select '#error_explanation li'
    get css_select('nav a[lang=nl]').sole['href']
    assert_response :success
    assert_select 'html[lang=nl] form[action=?] input[type=email]', user_password_path(locale: :nl)
  end

  test 'switching language keeps a password reset link usable' do
    user = create(:user)
    token = user.send_reset_password_instructions
    get edit_user_password_path(reset_password_token: token)
    get css_select('nav a[lang=nl]').sole['href']
    assert_response :success
    assert_select 'html[lang=nl] h1', text: I18n.t('devise.passwords.edit.header', locale: :nl)
    form = css_select('form#new_user').sole
    put form['action'], params: { user: {
      reset_password_token: form.at_css('#user_reset_password_token')['value'],
      password: 'replacement123', password_confirmation: 'replacement123'
    } }
    assert_response :redirect
    assert user.reload.valid_password?('replacement123')
  end
end
