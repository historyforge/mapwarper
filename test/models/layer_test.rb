require 'test_helper'

class LayerTest < ActiveSupport::TestCase
  setup do
    @layer = FactoryBot.create(:layer_with_maps)
  end
  
  teardown do
    @layer.send(:delete_tileindex)
  end
    
  test "be valid" do
    assert @layer.valid?
  end
  
  test "can have maps" do
    assert_equal 1, @layer.maps.count
  end
  
  test "can have and add rectified maps" do
    assert_equal 0, @layer.rectified_maps_count
    warped_map =  FactoryBot.create(:warped_map)
    @layer.maps << warped_map
    @layer.update_counts
    assert_equal 1, @layer.rectified_maps_count
  end
  
  test "a warped map defines its mosaic tile index and bounds" do
    layer = FactoryBot.create(:layer_with_warped_maps)
    warped_filename = layer.maps.first.warped_filename
    FileUtils.cp(Rails.root.join('test/fixtures/data/100x70map_warped.tif'), warped_filename)

    assert_not File.exist?(layer.tileindex_path)
    assert layer.create_tileindex

    assert File.exist?(layer.tileindex_path)
    index_info, error, status = Open3.capture3('ogrinfo', '-al', '-ro', layer.tileindex_path)
    assert status.success?, error
    assert_includes index_info, warped_filename

    layer.set_bounds
    assert layer.reload.bbox_geom, 'The mosaic must persist a PostGIS extent'
    assert_equal 4326, layer.bbox_geom.srid
    assert Layer.where(id: layer.id).where('ST_IsValid(bbox_geom) AND ST_Area(bbox_geom) > 0').exists?
    assert_equal 4, layer.bbox.split(',').size
    layer.bbox.split(',').zip([26.6456393, 58.3415076, 26.8259949, 58.4058083]).each do |actual, expected|
      assert_in_delta expected, Float(actual), 0.000001
    end
  ensure
    layer.send(:delete_tileindex) if layer && File.exist?(layer.tileindex_path)
    FileUtils.rm_f(warped_filename) if warped_filename
  end
end
