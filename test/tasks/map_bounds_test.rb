require 'test_helper'
require 'rake'

class MapBoundsTest < ActiveSupport::TestCase
  setup do
    @map = create(:warped_map)
    @original = @map.bbox
    @map.update!(bbox_geom: nil)
    FileUtils.cp(Rails.root.join('test/fixtures/data/100x70map_warped.tif'), @map.warped_filename)
  end

  teardown do
    FileUtils.rm_f(@map.warped_filename)
  end

  test "repair verifies the TIFF, preserves historical precision and audits only the missing geometry" do
    Map.with_auditing do
      run_task
      assert_equal @original, @map.reload.bbox
      assert @map.bbox_geom, 'the existing text alone does not constitute spatial bounds'
      assert Map.where(id: @map.id).where(<<~SQL).exists?
        ST_Equals(bbox_geom, ST_MakeEnvelope(26.64563925009777, 58.341507605975615,
                                             26.825994866513525, 58.4058083040021, 4326))
      SQL
      changes = @map.audits.last.audited_changes
      assert_includes changes, 'bbox_geom'
      refute_includes changes, 'bbox'
      assert_no_difference -> { @map.audits.count } do
        run_task
      end
    end
  end

  test "repairs published maps missing both fields and leaves unrectified maps alone" do
    @map.update!(status: :published, bbox: nil)
    other = create(:index_map, status: :available)
    run_task
    assert_equal :published, @map.reload.status
    assert_equal 4326, @map.bbox_geom.srid
    assert_equal [26.6456393, 58.3415076, 26.8259949, 58.4058083], @map.bbox.split(',').map(&:to_f)
    assert_nil other.reload.bbox_geom
  end

  test "explicit IDs restrict repairs and malformed IDs fail before writing" do
    other = create(:index_map, status: :warped)
    assert_raises(ArgumentError) { run_task(@map.id, 'bad') }
    assert_nil @map.reload.bbox_geom
    run_task(@map.id)
    assert @map.reload.bbox_geom
    assert_nil other.reload.bbox_geom
  end

  test "reports missing TIFFs, fails the batch and retains independently verified repairs" do
    other = create(:index_map, status: :warped)
    error = assert_raises(RuntimeError) { run_task }
    assert_includes error.message, other.warped_filename
    assert_nil other.reload.bbox_geom
    assert @map.reload.bbox_geom
  end

  test "rejects conflicting and malformed text without replacing it" do
    ['26,58,27,59', 'invalid', '26.6456393,58.3415076,26.8259949,58.4058083,'].each do |text|
      @map.update!(bbox: text)
      error = assert_raises(RuntimeError) { run_task }
      assert_includes error.message, @map.id.to_s
      assert_equal text, @map.reload.bbox
      assert_nil @map.bbox_geom
    end
  end

  test "flags unrelated changes from initialization without saving defaults" do
    @map.update_columns(mask_status: nil, rough_state: nil)
    error = assert_raises(RuntimeError) { run_task }
    assert_includes error.message, "Map #{@map.id}"
    assert_includes error.message, "mask_status"
    assert_includes error.message, "rough_state"
    assert_equal [nil, nil, nil], Map.where(id: @map.id).pick(:mask_status, :rough_state, :bbox_geom)
  end

  test "declining the repair leaves the selected map unchanged" do
    run_task(@map.id, answer: "n")
    assert_nil @map.reload.bbox_geom
  end

  test "rejects a raster labelled with another CRS even when the numbers agree" do
    source = Rails.root.join('test/fixtures/data/100x70map_warped.tif')
    _, stderr, status = Open3.capture3("#{GDAL_PATH}gdal_translate", "-a_srs", "EPSG:3857",
                                       source.to_s, @map.warped_filename)
    assert status.success?, stderr
    error = assert_raises(RuntimeError) { run_task }
    assert_includes error.message, 'EPSG:3857'
    assert_nil @map.reload.bbox_geom
    assert_equal @original, @map.bbox
  end

  test "regeneration replaces stale bounds and repair can restore text alone" do
    @map.update!(bbox: '26,58,27,59')
    run_task(task: 'map_regenbbox')
    polygon = @map.reload.bbox_geom
    assert_equal 4326, polygon.srid
    assert_in_delta 26.6456393, Float(@map.bbox.split(',').first), 1e-7
    @map.update!(bbox: nil)
    run_task
    assert_equal polygon, @map.reload.bbox_geom
    assert_not_nil @map.bbox
  end

  private

  def run_task(*ids, task: 'map_updatebbox', answer: 'y')
    Rake.with_application do
      Rails.application.load_tasks
      STDIN.stubs(:gets).returns(answer)
      capture_io { Rake::Task["warper:#{task}"].invoke(*ids.map(&:to_s)) }
    end
  end
end
