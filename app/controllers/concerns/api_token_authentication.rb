module ApiTokenAuthentication
  private

  def authenticate_user_from_token
    user_id = params[:user_id].presence || request.headers['X-User-Id']
    token = params[:user_token].presence || request.headers['X-User-Token']
    return unless user_id.is_a?(String) || user_id.is_a?(Integer)
    return unless token.is_a?(String) && token.present?

    user = User.find_for_authentication(id: user_id)
    return unless user && user.authentication_token.present?
    return unless Devise.secure_compare(user.authentication_token, token)

    request.env['devise.skip_trackable'] = true
    sign_in(user, store: false)
  end
end
