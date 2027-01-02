# frozen_string_literal: true

module ProductionCache
  def self.configuration(env, root: Rails.root)
    case env.fetch('MAPWARPER_CACHE_STORE', 'memory')
    when 'memory'
      memory_store(env)
    when 'file'
      if env.key?('MAPWARPER_CACHE_SIZE_MIB')
        raise ArgumentError, 'Unset MAPWARPER_CACHE_SIZE_MIB because the file store has no size limit'
      end

      [:file_store, root.join('tmp', 'cache', 'mapwarper')]
    else
      raise ArgumentError, 'MAPWARPER_CACHE_STORE must be memory or file'
    end
  end

  def self.memory_store(env)
    size = env.fetch('MAPWARPER_CACHE_SIZE_MIB', '128')
    unless /\A[0-9]+\z/.match?(size) && size.to_i.positive?
      raise ArgumentError, 'MAPWARPER_CACHE_SIZE_MIB must be a positive integer'
    end

    [:memory_store, { size: size.to_i.megabytes }]
  end
  private_class_method :memory_store
end
