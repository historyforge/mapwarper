require 'test_helper'

class BoundsSearchTest < ActionDispatch::IntegrationTest
  setup do
    @layer = create(:layer_with_warped_maps)
    @map = @layer.maps.first!
  end

  test "map and mosaic searches use WGS 84 bounds" do
    { "maps" => @map, "layers" => @layer }.each do |resource, record|
      assert_equal 4326, record.reload.bbox_geom.srid
      path = "/#{resource}/geosearch.json"
      get path
      assert_response :success
      item = response.parsed_body.fetch("items").sole
      assert_equal record.id, item.fetch("id")
      refute item.key?("cached_tag_list")

      get path, params: { bbox: "26.7,58.3,27,59", operation: "intersect" }
      assert_response :success
      assert_equal [record.id], response.parsed_body.fetch("items").pluck("id")

      get path, params: { bbox: "26.7,58.3,27,59", operation: "within" }
      assert_response :success
      assert_empty response.parsed_body.fetch("items")

      get path, params: { bbox: "26,58,27,59", operation: "within" }
      assert_response :success
      assert_equal [record.id], response.parsed_body.fetch("items").pluck("id")
    end
  end
end
