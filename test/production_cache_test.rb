require 'test_helper'
require_relative '../lib/production_cache'

class ProductionCacheTest < ActiveSupport::TestCase
  test 'defaults to a 128 MiB memory store' do
    assert_equal [:memory_store, { size: 128 * 1024 * 1024 }], ProductionCache.configuration({})
  end

  test 'evicts old entries when the configured budget is exceeded' do
    config = ProductionCache.configuration('MAPWARPER_CACHE_SIZE_MIB' => '1')
    cache = ActiveSupport::Cache.lookup_store(*config)
    image = 'x'.b * 400_000
    cache.write('first', image)
    cache.write('second', image)
    assert cache.exist?('first')

    cache.write('third', image)
    refute cache.exist?('first')
    assert_equal image, cache.read('third')
  end

  test 'rejects invalid cache sizes instead of silently changing the budget' do
    ['', '0', '-1', '1.5', '64MB', 'abc'].each do |value|
      error = assert_raises(ArgumentError) { ProductionCache.configuration('MAPWARPER_CACHE_SIZE_MIB' => value) }
      assert_match(/MAPWARPER_CACHE_SIZE_MIB/, error.message)
    end
  end
end
