# The Rails router signals a miss with X-Cascade. Handle that result before
# DebugExceptions turns it into a RoutingError with a full backtrace.
class UnmatchedRoute
  def initialize(app)
    @app = app
    @pages = ActionDispatch::PublicExceptions.new(Rails.public_path)
  end

  def call(env)
    status, headers, body = response = @app.call(env)
    return response unless status == 404 && headers[ActionDispatch::Constants::X_CASCADE] == 'pass'

    body.close if body.respond_to?(:close)
    Rails.logger.info('Completed 404 Not Found (unmatched route)')
    @pages.call(env.merge('PATH_INFO' => '/404', 'action_dispatch.original_request_method' => env['REQUEST_METHOD']))
  end
end
