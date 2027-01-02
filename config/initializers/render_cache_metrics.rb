# frozen_string_literal: true

if Rails.env.production?
  case ENV.fetch('MAPWARPER_CACHE_METRICS', 'false')
  when 'true'
    require_relative '../../lib/render_cache_metrics'
    metrics = RenderCacheMetrics.new
    metrics.subscribe { metrics.start_reporting }
  when 'false'
    # Disabled by default.
  else
    raise ArgumentError, 'MAPWARPER_CACHE_METRICS must be true or false'
  end
end
