require 'test_helper'

class ListSortingTest < ActionDispatch::IntegrationTest
  test 'map and mosaic lists reject invalid keys and orders before querying' do
    [maps_path, layers_path].each do |path|
      %w[88888 not_a_column].each do |key|
        get path, params: { sort_key: key, sort_order: 'desc' }
        assert_response :bad_request
      end
      get path, params: { sort_key: 'updated_at', sort_order: 'invalid' }
      assert_response :bad_request
      get path, params: { sort_key: ['updated_at'], sort_order: 'asc' }
      assert_response :bad_request
    end
  end

  test 'mosaic search can sort by percent rectified' do
    layer = create(:layer_with_maps, name: 'Hilltown')
    get layers_path, params: { query: 'Hilltown', sort_key: 'percent', sort_order: 'asc' }
    assert_response :success
    assert_select '#results a', text: layer.name
  end

  test 'ascending API lists use their documented default key when only direction is specified' do
    newer = create(:layer, name: 'Newer')
    older = create(:layer, name: 'Older')
    older.update_column(:updated_at, 2.days.ago)
    get api_v1_layers_path(format: :json), params: { sort_order: 'asc' }
    assert_response :success
    ids = JSON.parse(response.body).fetch('data').pluck('id')
    assert_operator ids.index(older.id.to_s), :<, ids.index(newer.id.to_s)
    get api_v1_gcps_path(format: :json), params: { sort_order: 'asc' }
    assert_response :success
  end
end
