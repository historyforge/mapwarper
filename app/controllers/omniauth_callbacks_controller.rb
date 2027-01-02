class OmniauthCallbacksController < Devise::OmniauthCallbacksController
  rescue_from User::RegistrationClosed do
    head :forbidden
  end

  def authenticate_provider
    @user = User.find_or_register_oauth(request.env.fetch("omniauth.auth"))
    flash[:notice] = I18n.t("devise.omniauth_callbacks.success", kind: action_name.capitalize)
    sign_in_render_or_redirect
  end

  alias twitter authenticate_provider
  alias osm authenticate_provider
  alias mediawiki authenticate_provider
  alias github authenticate_provider
  alias facebook authenticate_provider
  private :authenticate_provider

  protected
  
  def sign_in_render_or_redirect
    # sign_in_and_redirect @user, :event => :authentication
    sign_in @user, :event => :authentication
    
    if Features.api? && ['inAppBrowser', 'newWindow'].include?(omniauth_window_type)
      render :layout => nil, :template => "devise/omniauth_external_window"
    else
      redirect_to after_sign_in_path_for(@user)
    end
    
  end
  
  def user_json(user)
    @user.as_json(:only => [:id, :login, :email, :provider, :uid, :authentication_token] )
  end
  
  ####
  # From  https://github.com/lynndylanhurley/devise_token_auth/blob/master/app/controllers/devise_token_auth/omniauth_callbacks_controller.rb (DWTF license)
  ####

  def omniauth_window_type
    omniauth_params.nil? ? params['omniauth_window_type'] : omniauth_params['omniauth_window_type']
  end
  
  def omniauth_params
    if !defined?(@_omniauth_params)
      if request.env['omniauth.params'] && request.env['omniauth.params'].any?
        @_omniauth_params = request.env['omniauth.params']
      elsif session['dta.omniauth.params'] && session['dta.omniauth.params'].any?
        @_omniauth_params ||= session.delete('dta.omniauth.params')
        @_omniauth_params
      elsif params['omniauth_window_type']
        @_omniauth_params = params.slice('omniauth_window_type', 'auth_origin_url', 'resource_class', 'origin')
      else
        @_omniauth_params = {}
      end
    end
    @_omniauth_params
    
  end  

end
