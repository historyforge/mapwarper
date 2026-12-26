require 'test_helper'

class LayerTest < ActiveSupport::TestCase
  setup do
    @layer = FactoryGirl.create(:layer_with_maps)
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
    warped_map =  FactoryGirl.create(:warped_map)
    @layer.maps << warped_map
    @layer.update_counts
    assert_equal 1, @layer.rectified_maps_count
  end
  
  test "can create a tileindex for a warped map" do
    layer = FactoryGirl.create(:layer_with_warped_maps)
    warped_filename = layer.maps.first.warped_filename
    FileUtils.cp(Rails.root.join('test/fixtures/data/100x70map_warped.tif'), warped_filename)

    assert_not File.exist?(layer.tileindex_path)
    layer.create_tileindex

    assert File.exist?(layer.tileindex_path)
    index_info, error, status = Open3.capture3('ogrinfo', '-al', '-ro', layer.tileindex_path)
    assert status.success?, error
    assert_includes index_info, warped_filename
  ensure
    layer.send(:delete_tileindex) if layer && File.exist?(layer.tileindex_path)
    FileUtils.rm_f(warped_filename) if warped_filename
  end
end
