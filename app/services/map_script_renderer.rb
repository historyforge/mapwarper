require 'json'
require 'excon'

class MapScriptRenderer
  class Error < StandardError; end
  class Unavailable < Error; end

  Result = Struct.new(:body, :content_type)
  OWS_PARAMETERS = %w[REQUEST VERSION TRANSPARENT TRANSPARENCY SERVICE SRS CRS WIDTH HEIGHT BBOX FORMAT LAYERS].freeze

  def self.parameters(params)
    normalized = {}
    params.each_pair do |name, value|
      key = name.upcase
      normalized[key] = value if OWS_PARAMETERS.include?(key) && value.is_a?(String)
    end
    if normalized['REQUEST'].blank?
      raise ActionController::BadRequest, 'Missing WMS REQUEST'
    end

    # JOSM substitutes these fields before requesting a map.
    %w[SRS CRS BBOX WIDTH HEIGHT].each do |key|
      if normalized[key]&.match?(/\A\{\w+\}\z/)
        raise ActionController::BadRequest, "Unexpanded WMS #{key}"
      end
    end
    normalized
  end

  def self.render(parameters:, online_resource:, rasters:)
    input = { parameters: parameters, online_resource: online_resource, rasters: rasters }
    socket = ENV.fetch('MAPSCRIPT_SOCKET') { Rails.root.join('tmp', 'mapscript.sock').to_s }
    response = Excon.post(
      'unix:///',
      socket: socket,
      disable_proxy: true,
      path: '/render',
      headers: { 'Host' => 'localhost', 'Content-Type' => 'application/json' },
      body: JSON.generate(input),
      connect_timeout: 1,
      write_timeout: 2,
      read_timeout: 35
    )

    unless response.status == 200
      raise Error, "MapScript returned HTTP #{response.status}"
    end

    content_type = response.headers['Content-Type']
    if content_type.to_s.empty? || response.body.empty?
      raise Error, 'MapScript returned an invalid response'
    end

    Result.new(response.body.b, content_type)
  rescue Excon::Error::Socket, Excon::Error::Timeout => error
    raise Unavailable, "MapScript is unavailable on #{socket}: #{error.message}"
  end
end
