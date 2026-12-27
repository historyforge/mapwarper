require 'test_helper'
require 'support/overview_short_write'
require 'rake'

class RectifiedOverviewsTest < ActiveSupport::TestCase
  include OverviewShortWrite
  setup do
    @map = create(:warped_map, status: :published)
    @path = @map.warped_filename
    FileUtils.cp(Rails.root.join('test/fixtures/data/100x70map_warped.tif'), @path)
  end

  teardown do
    FileUtils.rm_f(@path)
  end

  test 'audit and repair a truncated overview without changing the published image or its bounds' do
    layer = create(:layer)
    layer.maps << @map
    layer_version = layer.reload.cache_key_with_version
    map_version = @map.reload.cache_key_with_version
    original = @map.attributes.slice('bbox', 'status', 'rectified_at')
    pixels = full_resolution_pixels
    File.truncate(@path, File.size(@path) - 50)
    damaged = File.binread(@path)

    assert_includes run_task(@map.id, answer: 'n'), 'Unreadable 2x1 overview'
    assert_equal damaged, File.binread(@path)
    assert_equal map_version, @map.reload.cache_key_with_version

    assert_includes run_task(@map.id), 'repaired'
    assert_equal pixels, full_resolution_pixels
    assert_equal original, @map.reload.attributes.slice(*original.keys)
    refute_equal map_version, @map.cache_key_with_version
    refute_equal layer_version, layer.reload.cache_key_with_version
    info, errors, status = Open3.capture3('gdalinfo', '-json', '-checksum', @path)
    assert status.success?, errors
    assert_empty errors
    JSON.parse(info).fetch('bands').each do |band|
      assert_equal [[58, 21], [29, 11], [15, 6], [8, 3], [4, 2], [2, 1]], band.fetch('overviews').pluck('size')
      assert band.fetch('overviews').all? { |level| level.fetch('checksum') >= 0 }
    end
    repaired = File.binread(@path)
    assert_includes run_task(@map.id), '0 maps selected'
    assert_equal repaired, File.binread(@path)
  end

  test 'requires explicit rectified maps and rejects missing TIFFs before repairing anything' do
    assert_raises(ArgumentError) { run_task }
    assert_raises(ArgumentError) { run_task(@map.id, 'invalid') }
    assert_raises(ArgumentError) { run_task(@map.id, create(:another_available_map).id) }
    assert_raises(ArgumentError) { run_task(@map.id, -1) }
    FileUtils.rm(@path)
    assert_raises(RectifiedTiff::Error) { run_task(@map.id) }
  end

  test 'a failed staged rebuild leaves the serving TIFF and cache version untouched' do
    write_base_only
    original = File.binread(@path)
    version = @map.reload.cache_key_with_version

    with_overview_short_write do
      error = assert_raises(RectifiedTiff::Error) { run_task(@map.id) }
      assert_match(/Unreadable .* overview/, error.message)
    end
    assert_equal original, File.binread(@path)
    assert_equal version, @map.reload.cache_key_with_version
  end

  test 'rebuilds missing levels' do
    write_base_only
    assert_includes run_task(@map.id), 'Missing or incorrect overview levels'
    assert_includes run_task(@map.id), 'healthy'
  end

  test 'refuses a truncated full-resolution image' do
    write_base_only
    File.truncate(@path, File.size(@path) - 100)
    damaged = File.binread(@path)
    error = assert_raises(RectifiedTiff::Error) { run_task(@map.id) }
    assert_match(/full-resolution/, error.message)
    assert_equal damaged, File.binread(@path)
  end

  private

  def write_base_only
    system('gdal_translate', '-q', '-co', 'TILED=YES', Rails.root.join('test/fixtures/data/100x70map_warped.tif').to_s,
           @path, exception: true)
  end

  def full_resolution_pixels
    Dir.mktmpdir do |dir|
      raw = File.join(dir, 'pixels')
      system('gdal_translate', '-q', '-of', 'ENVI', @path, raw, exception: true)
      File.binread(raw)
    end
  end

  def run_task(*ids, answer: 'y')
    output = nil
    Rake.with_application do
      Rails.application.load_tasks
      STDIN.stubs(:gets).returns(answer)
      output = capture_io { Rake::Task['warper:repair_overviews'].invoke(*ids.map(&:to_s)) }.first
    end
    output
  end
end
