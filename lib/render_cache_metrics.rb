# frozen_string_literal: true

class RenderCacheMetrics
  EVENTS = /\Acache_(fetch_hit|generate|prune)\.active_support\z/
  INTERVAL = 300
  MEMORY_CURRENT = '/sys/fs/cgroup/memory.current'

  def initialize
    @mutex = Mutex.new
    reset
  end

  def subscribe(&on_start)
    ActiveSupport::Notifications.monotonic_subscribe(EVENTS) do |name, started, finished, _, payload|
      next unless payload.key?(:mapwarper_route) || name == 'cache_prune.active_support'

      @mutex.synchronize do
        # A preloaded Puma forks after subscription. Each worker needs its own timer.
        if @pid != Process.pid
          reset
          @pid = Process.pid
          on_start.call if on_start
        end
        record(name, finished - started, payload)
      end
    end
  end

  def start_reporting
    Thread.new do
      Thread.current.name = 'render-cache-metrics'
      loop do
        sleep INTERVAL
        Rails.logger.info("render_cache_metrics #{JSON.generate(snapshot)}")
      end
    end
  end

  def snapshot
    data = @mutex.synchronize do
      result = { pid: Process.pid, since: @since, routes: @routes, prunes: @prunes,
                 max_before_prune_bytes: @max_before_prune }
      reset
      result
    end
    data[:cgroup_bytes] = Integer(File.read(MEMORY_CURRENT)) if File.file?(MEMORY_CURRENT)
    data
  end

  private

  def record(name, seconds, payload)
    if name == 'cache_prune.active_support'
      @prunes += 1
      @max_before_prune = [@max_before_prune, payload.fetch(:from)].max
      return
    end

    counts = @routes.fetch(payload.fetch(:mapwarper_route))
    if payload.key?(:exception_object)
      counts[:render_errors] += 1
    elsif name == 'cache_fetch_hit.active_support'
      counts[:hits] += 1
    else
      counts[:misses] += 1
      counts[:render_ms] += seconds * 1000
    end
  end

  def reset
    @since = Time.now.utc.iso8601
    @routes = %i[wms xyz probe].to_h do |route|
      [route, { hits: 0, misses: 0, render_errors: 0, render_ms: 0.0 }]
    end
    @prunes = @max_before_prune = 0
  end
end
