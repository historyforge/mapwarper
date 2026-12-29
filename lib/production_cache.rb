# frozen_string_literal: true

module ProductionCache
  def self.configuration(env)
    size = env.fetch('MAPWARPER_CACHE_SIZE_MIB', '128')
    unless /\A[0-9]+\z/.match?(size) && size.to_i.positive?
      raise ArgumentError, 'MAPWARPER_CACHE_SIZE_MIB must be a positive integer'
    end

    [:memory_store, { size: size.to_i.megabytes }]
  end
end
