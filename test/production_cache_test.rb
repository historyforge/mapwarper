require 'test_helper'
require_relative '../lib/production_cache'
require_relative '../lib/render_cache_metrics'

class ProductionCacheTest < ActiveSupport::TestCase
  test 'production defaults to a bounded nonpersistent Redis server shared by clients' do
    url = ENV.fetch('MAPWARPER_TEST_REDIS_URL')
    type, options = ProductionCache.configuration({ 'MAPWARPER_REDIS_URL' => url })
    assert_equal :redis_cache_store, type
    client = Redis.new(url: options.fetch(:url))
    expected = Integer(ENV.fetch('MAPWARPER_CACHE_SIZE_MIB', '256')).megabytes
    assert_equal expected.to_s, client.config(:get, 'maxmemory').fetch('maxmemory')
    assert_equal 'allkeys-lru', client.config(:get, 'maxmemory-policy').fetch('maxmemory-policy')
    assert_equal '', client.config(:get, 'save').fetch('save')
    assert_equal 'no', client.config(:get, 'appendonly').fetch('appendonly')
    cache = ActiveSupport::Cache.lookup_store(type, options)
    ProductionCache.verify!(cache)
    key = "test/#{SecureRandom.uuid}"
    assert cache.write(key, 'shared', expires_in: 1.minute)
    assert client.exists?("#{options.fetch(:namespace)}:#{key}")
    reader = ActiveSupport::Cache.lookup_store(type, options)
    assert_equal 'shared', reader.read(key)
    assert cache.delete(key)
  ensure
    client&.close
  end

  test 'a Redis connection failure cannot pass the production boot check' do
    cache = ActiveSupport::Cache::RedisCacheStore.new(url: 'redis://127.0.0.1:1', reconnect_attempts: 0)
    error = assert_raises(RuntimeError) { ProductionCache.verify!(cache) }
    assert_match(/Cache round trip failed/, error.message)
  end

  test 'default is the Compose redis service and an empty URL is invalid' do
    type, options = ProductionCache.configuration({})
    assert_equal :redis_cache_store, type
    assert_equal 'redis://redis:6379/0', options.fetch(:url)
    assert_raises(ArgumentError) { ProductionCache.configuration({ 'MAPWARPER_REDIS_URL' => '' }) }
  end

  test 'memory defaults to 128 MiB when explicitly selected' do
    assert_equal [:memory_store, { size: 128 * 1024 * 1024 }], ProductionCache.configuration({ 'MAPWARPER_CACHE_STORE' => 'memory' })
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
      %w[redis memory].each do |store|
        error = assert_raises(ArgumentError) do
          ProductionCache.configuration({ 'MAPWARPER_CACHE_STORE' => store, 'MAPWARPER_CACHE_SIZE_MIB' => value })
        end
        assert_match(/MAPWARPER_CACHE_SIZE_MIB/, error.message)
      end
    end
  end
end
