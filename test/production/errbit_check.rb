# Run in the production web image with networking disabled. See deploy/hfmaps/README.md.
require 'socket'
require 'timeout'

abort 'Use an isolated production image' unless ENV['RAILS_ENV'] == 'production'
server = TCPServer.new('127.0.0.1', 0)
ENV['AIRBRAKE_URL'] = "http://127.0.0.1:#{server.addr[1]}"
ENV['AIRBRAKE_ID'] = '1'
ENV['AIRBRAKE_KEY'] = 'synthetic-key'
require './config/environment'

abort 'Missing Airbrake middleware' unless Rails.application.middleware.any? { |m| m.klass == Airbrake::Rack::Middleware }

class TestNotice < StandardError; end

app = Airbrake::Rack::Middleware.new(->(_env) { raise TestNotice, 'Errbit delivery check' })
request = Rack::MockRequest.env_for(
  '/maps/1?user_token=private-query',
  'HTTP_COOKIE' => 'session=private-cookie',
  'HTTP_AUTHORIZATION' => 'Bearer private-token',
  'rack.session' => { 'key' => 'private-session' }
)
begin
  app.call(request)
  abort 'The middleware swallowed the exception'
rescue TestNotice
  # The application exception must still propagate after notification.
end

Timeout.timeout(10) do
  client = server.accept
  headers = client.gets("\r\n\r\n")
  abort 'Unexpected endpoint' unless headers.start_with?('POST /api/v3/projects/1/notices ')
  abort 'Missing authorization' unless headers.include?('Bearer synthetic-key')
  body = client.read(Integer(headers[/Content-Length: (\d+)/i, 1]))
  client.write("HTTP/1.1 201 Created\r\nContent-Type: application/json\r\nContent-Length: 10\r\nConnection: close\r\n\r\n{\"id\":\"1\"}")
  client.close

  abort 'Request data leaked' if body.include?('private-')
  notice = JSON.parse(body)
  context = notice.fetch('context')
  abort 'Incorrect environment' unless context.fetch('environment') == 'production'
  # Errbit can create an empty problem if notifier metadata is missing.
  %w[name version].each { |field| abort "Missing notifier #{field}" if context.dig('notifier', field).blank? }
  error = notice.fetch('errors').first
  abort 'Missing error message' unless error.fetch('message').include?('Errbit delivery check')
  abort 'Missing backtrace' if error.fetch('backtrace').empty?
end
puts 'Errbit notice verified'
