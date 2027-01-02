require 'test_helper'
require_relative '../lib/production_cache'
require_relative '../lib/render_cache_metrics'

class ProductionCacheTest < ActiveSupport::TestCase
  test 'defaults to a 128 MiB memory store' do
    assert_equal [:memory_store, { size: 128 * 1024 * 1024 }], ProductionCache.configuration({})
  end

  test 'rejects unknown and empty store names' do
    ['', 'disk'].each do |store|
      error = assert_raises(ArgumentError) { ProductionCache.configuration({ 'MAPWARPER_CACHE_STORE' => store }) }
      assert_match(/MAPWARPER_CACHE_STORE/, error.message)
    end
  end

  test 'rejects a memory budget for the unbounded file store' do
    error = assert_raises(ArgumentError) do
      ProductionCache.configuration({ 'MAPWARPER_CACHE_STORE' => 'file', 'MAPWARPER_CACHE_SIZE_MIB' => '64' })
    end
    assert_match(/MAPWARPER_CACHE_SIZE_MIB/, error.message)
  end

  test 'metrics record real memory store pruning and reset each interval' do
    metrics = RenderCacheMetrics.new
    starts = 0
    subscription = metrics.subscribe { starts += 1 }
    cache = ActiveSupport::Cache::MemoryStore.new(size: 1.megabyte)
    3.times { |i| cache.write(i.to_s, 'x'.b * 400_000) }
    report = metrics.snapshot
    assert_equal 1, report[:prunes]
    assert_operator report[:max_before_prune_bytes], :>=, 1_200_000
    assert_equal 0, metrics.snapshot[:prunes]
    cache.fetch('tile', mapwarper_route: :xyz) { 'data' }
    assert_equal 1, starts
  ensure
    ActiveSupport::Notifications.unsubscribe(subscription)
  end

  test 'evicts old entries when the configured budget is exceeded' do
    config = ProductionCache.configuration({ 'MAPWARPER_CACHE_STORE' => 'memory', 'MAPWARPER_CACHE_SIZE_MIB' => '1' })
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
      error = assert_raises(ArgumentError) { ProductionCache.configuration({ 'MAPWARPER_CACHE_SIZE_MIB' => value }) }
      assert_match(/MAPWARPER_CACHE_SIZE_MIB/, error.message)
    end
  end
end
