require 'test_helper'

class MapAlignmentTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    sign_in create(:admin)
    @source = create(:warped_map)
    @destination = create(:another_available_map)
    @hard = create(:gcp_1, map: @source, name: 'corner')
    @soft = create(:gcp_2, map: @source, name: 'estimate', soft: true)
    @old = create(:gcp_3, map: @destination)
    @source_rows = rows(@source)
  end

  teardown do
    FileUtils.rm_f(@source.warped_filename)
  end

  test 'original alignment copies both kinds of point and shifts only pixel coordinates' do
    source_audits = @hard.audits.ids
    Gcp.with_auditing { align('original', 'east', append: 'false') }
    assert_redirected_to warp_map_path(@destination)
    assert_equal @source_rows, rows(@source)
    assert_not Gcp.exists?(@old.id)
    copy = @destination.gcps.hard.sole
    assert_copy @hard, copy, x: @hard.x - 100
    assert_equal ['create'], copy.audits.pluck(:action)
    assert_equal source_audits, @hard.reload.audits.ids
    assert_copy @soft, @destination.gcps.soft.sole, x: @soft.x - 100
  end

  test 'warped alignment copies only hard points and shifts by the actual TIFF extent' do
    system('gdal_translate', '-q', '-a_srs', 'EPSG:4326', '-a_ullr', '26', '59', '26.5', '58.75',
           @source.unwarped_filename, @source.warped_filename, exception: true)
    align('warped', 'north', append: 'false')
    assert_redirected_to warp_map_path(@destination)
    assert_equal @source_rows, rows(@source)
    copy = @destination.gcps.sole
    assert_copy @hard, copy, lat: @hard.lat + 0.25
    copy.destroy!
    assert_equal @source_rows, rows(@source)
  end

  test 'choosing not to overwrite keeps existing destination points' do
    align('original', 'south', append: 'true')
    assert_redirected_to warp_map_path(@destination)
    assert @destination.gcps.exists?(@old.id)
    assert_copy @hard, @destination.gcps.find_by!(name: 'corner'), y: @hard.y - 70
    assert_equal @source_rows, rows(@source)
  end

  test 'a missing rectified TIFF cannot erase destination points' do
    before = rows(@destination)
    assert_raises(RasterBoundsError) { @destination.align_with_warped(@source.id, 'west') }
    assert_equal before, rows(@destination)
    assert_equal @source_rows, rows(@source)
  end

  test 'an invalid point rolls back replacement and any preceding copies' do
    @soft.update_column(:x, nil)
    before = rows(@destination)
    originals = rows(@source)
    assert_raises(ActiveRecord::RecordInvalid) { @destination.align_with_original(@source.id, 'north') }
    assert_equal before, rows(@destination)
    assert_equal originals, rows(@source)
  end

  test 'a reference without hard points cannot clear destination points' do
    @hard.destroy!
    before = rows(@destination)
    align('original', 'east', append: 'false')
    assert_response :unprocessable_entity
    assert_equal before, rows(@destination)
  end

  test 'a map cannot replace its own points' do
    before = rows(@destination)
    align('original', 'east', append: 'false', source: @destination)
    assert_response :unprocessable_entity
    assert_equal before, rows(@destination)
  end

  private

  def align(type, direction, append:, source: @source)
    post warp_aligned_map_path(@destination), params: {
      srcmap: source.id, destmap: @destination.id, align_type: type, align: direction, append: append
    }
  end

  def rows(map)
    Gcp.where(map_id: map.id).order(:id).map(&:attributes)
  end

  def assert_copy(original, copy, **changes)
    refute_equal original.id, copy.id
    fields = %w[x y lat lon name soft]
    assert_equal original.attributes.slice(*fields).merge(changes.stringify_keys), copy.attributes.slice(*fields)
  end
end
