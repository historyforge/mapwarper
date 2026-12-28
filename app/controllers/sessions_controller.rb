class SessionsController < Devise::SessionsController
  skip_before_action :verify_authenticity_token, :if => :json_request?
  respond_to :html, :json

  rescue_from ActionController::InvalidAuthenticityToken do |error|
    raise error unless action_name == 'create' && request.format == Mime[:html]

    # Verification runs before the locale callback. Start a fresh GET without
    # replaying credentials or clearing Devise's stored destination.
    with_request_locale do
      redirect_to new_user_session_path, status: :see_other, alert: t('devise.sessions.form_expired')
    end
  end
  
  protected
 
  def json_request?
    request.format.json?
  end
end
