# Load the Rails application.
require File.expand_path('../application', __FILE__)

# Initialize the Rails application.
Rails.application.initialize!

# Devise registers Warden strategies and the OmniAuth path when routes are drawn.
# Both middleware run before lazy route loading on the first request.
Rails.application.reload_routes_unless_loaded
