# frozen_string_literal: true

module ProductionCache
  def self.configuration(env, root: Rails.root)
    case env.fetch('MAPWARPER_CACHE_STORE', 'redis')
    when 'redis'
      # Compose applies the budget to the shared server, never per Puma worker.
      size_mib(env, '256')
      url = env.fetch('MAPWARPER_REDIS_URL', 'redis://redis:6379/0')
      raise ArgumentError, 'MAPWARPER_REDIS_URL cannot be blank' if url.blank?

      [:redis_cache_store, { url: url, namespace: 'mapwarper',
                             compress: false, reconnect_attempts: 0 }]
    when 'memory'
      [:memory_store, { size: size_mib(env, '128').megabytes }]
    when 'file'
      if env.key?('MAPWARPER_CACHE_SIZE_MIB')
        raise ArgumentError, 'Unset MAPWARPER_CACHE_SIZE_MIB because the file store has no size limit'
      end

      [:file_store, root.join('tmp', 'cache', 'mapwarper')]
    else
      raise ArgumentError, 'MAPWARPER_CACHE_STORE must be redis, memory or file'
    end
  end

  # The Rails adapter treats a Redis outage as a miss. At boot we require
  # proof that Rails can actually write and retrieve a value.
  def self.verify!(cache)
    key = "startup/#{SecureRandom.uuid}"
    unless cache.write(key, key, expires_in: 1.minute) && cache.read(key) == key
      raise "Cache round trip failed for #{cache.class.name}"
    end
    cache.delete(key)
  end

  def self.size_mib(env, default)
    size = env.fetch('MAPWARPER_CACHE_SIZE_MIB', default)
    unless /\A[0-9]+\z/.match?(size) && size.to_i.positive?
      raise ArgumentError, 'MAPWARPER_CACHE_SIZE_MIB must be a positive integer'
    end

    size.to_i
  end
  private_class_method :size_mib
end
