module DeviseHelper
  # Validation failures render the form at its submission URL. Language
  # links must always point to the corresponding GET route.
  def auth_locale_path(locale)
    action = %w[create new].include?(action_name) ? :new : :edit
    options = { action: action, locale: locale, only_path: true }
    if controller_name == 'passwords' && action == :edit
      options[:reset_password_token] = resource.reset_password_token
    end
    url_for(options)
  end
end
