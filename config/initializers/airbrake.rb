if defined?(Airbrake) && ENV.key?('AIRBRAKE_ID')
  Airbrake.configure do |config|
    config.project_id = ENV.fetch('AIRBRAKE_ID')
    config.project_key = ENV.fetch('AIRBRAKE_KEY')
    raise 'AIRBRAKE_KEY must not be empty' if config.project_key.blank?

    config.error_host = ENV.fetch('AIRBRAKE_URL')
    raise 'AIRBRAKE_URL must not be empty' if config.error_host.blank?

    config.environment = Rails.env
    config.ignore_environments = %w[development test]

    # Errbit accepts notices. Do not contact Airbrake for settings or telemetry.
    config.remote_config = false
    config.performance_stats = false
    config.query_stats = false
    config.job_stats = false
  end

  ignored = %w[ActiveRecord::RecordNotFound AbstractController::ActionNotFound SIGTERM]
  Airbrake.add_filter do |notice|
    if notice[:errors].any? { |error| ignored.include?(error[:type]) }
      notice.ignore!
      next
    end

    # Keep the exception, backtrace and route without collecting request data.
    notice[:context].slice!(:notifier, :environment, :component, :action, :route, :httpMethod,
                            :severity, :version, :versions, :rootDirectory)
    notice[:environment].clear
    notice[:params].clear
    notice[:session] = {}
  end
end
