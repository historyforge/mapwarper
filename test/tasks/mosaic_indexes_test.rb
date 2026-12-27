require 'test_helper'
require 'rake'

class MosaicIndexesTest < ActiveSupport::TestCase
  setup do
    @sheet = create(:warped_map)
    @layer = Layer.create!(name: 'Atlas', is_visible: false)
    @layer.maps << @sheet
    FileUtils.cp(Rails.root.join('test/fixtures/data/100x70map_warped.tif'), @sheet.warped_filename)
    @layer.update_layer
  end

  teardown do
    @layer.send(:delete_tileindex)
    FileUtils.rm_f(@sheet.warped_filename)
    FileUtils.rm_f(@bad_path) if @bad_path
  end

  test 'audits without writing, scopes by ID and clears obsolete files including orphan sidecars' do
    @layer.maps.clear
    other = Layer.create!(name: 'Other')
    sidecar = other.tileindex_path.sub(/\.shp$/, '.prj')
    File.write(sidecar, 'obsolete')
    assert_raises(ArgumentError) { run_task(@layer.id, 'bad') }
    assert_raises(ArgumentError) { run_task(@layer.id, -1) }
    assert_includes run_task(answer: 'n'), "Mosaic #{@layer.id} (Atlas)"
    assert File.exist?(@layer.tileindex_path)
    run_task(@layer.id)
    assert File.exist?(sidecar)
    assert_empty Dir[@layer.tileindex_path.sub(/\.shp$/, '.*')]
    assert_nil @layer.reload.bbox
    assert_nil @layer.bbox_geom
    assert_equal [0, 0], @layer.values_at(:maps_count, :rectified_maps_count)
    run_task
    refute File.exist?(sidecar)
  end

  test 'rebuilds a stale index from surviving members and leaves a verified index untouched' do
    deleted = create(:warped_map, upload_file_name: 'deleted.png')
    deleted.update!(filename: "deleted-#{deleted.id}.tif")
    FileUtils.cp(@sheet.unwarped_filename, deleted.unwarped_filename)
    FileUtils.cp(@sheet.warped_filename, deleted.warped_filename)
    @layer.maps << deleted
    @layer.update_layer
    LayersMap.where(map_id: deleted.id).delete_all
    deleted.destroy!
    refute File.exist?(deleted.unwarped_filename)
    assert File.exist?(@sheet.unwarped_filename)
    @layer.update_counts
    assert_includes run_task, 'index paths differ'
    output, error, status = Open3.capture3('ogrinfo', '-al', '-ro', @layer.tileindex_path)
    assert status.success?, error
    assert_includes output, @sheet.warped_filename
    refute_includes output, deleted.warped_filename
    version = @layer.reload.cache_key_with_version
    assert_includes run_task, '0 mosaics selected'
    assert_equal version, @layer.reload.cache_key_with_version
  end

  test 'repairs missing components, counts and bounds independently' do
    File.delete(@layer.tileindex_path.sub(/\.shp$/, '.shx'))
    assert_includes run_task, 'incomplete index'
    assert File.exist?(@layer.tileindex_path.sub(/\.shp$/, '.shx'))
    @layer.update_columns(maps_count: 10)
    assert_includes run_task, 'incorrect counts'
    assert_equal 1, @layer.reload.maps_count
    @layer.update_columns(bbox_geom: nil)
    assert_includes run_task, 'inconsistent bounds'
    assert_equal 4326, @layer.reload.bbox_geom.srid
  end

  test 'reports missing inputs and refuses partial GDAL output without replacing the previous index' do
    bad = create(:warped_map, upload_file_name: 'bad.png')
    @layer.maps << bad
    original = File.binread(@layer.tileindex_path.sub(/\.shp$/, '.dbf'))
    error = assert_raises(RuntimeError) { run_task }
    assert_includes error.message, bad.warped_filename
    @bad_path = bad.warped_filename
    File.write(@bad_path, 'invalid raster')
    error = assert_raises(RuntimeError) { run_task }
    assert_includes error.message, "Mosaic #{@layer.id}"
    assert_equal original, File.binread(@layer.tileindex_path.sub(/\.shp$/, '.dbf'))
    assert_equal 2, @layer.reload.maps.count
  end

  test 'a failed shared deletion preserves every membership, raster and serving index' do
    other = Layer.create!(name: 'Incomplete atlas')
    other.maps << @sheet
    missing = create(:warped_map, upload_file_name: 'missing.png')
    other.maps << missing
    assert_raises(MosaicIndex::Error) { @sheet.destroy! }
    assert_equal [@sheet.id], @layer.reload.map_ids
    assert_equal [@sheet.id, missing.id].sort, other.reload.map_ids.sort
    assert File.file?(@sheet.warped_filename)
    assert File.file?(@layer.tileindex_path)
  end

  private

  def run_task(*ids, answer: 'y')
    output = nil
    Rake.with_application do
      Rails.application.load_tasks
      STDIN.stubs(:gets).returns(answer)
      output = capture_io { Rake::Task['warper:repair_mosaic_indexes'].invoke(*ids.map(&:to_s)) }.first
    end
    output
  end
end
