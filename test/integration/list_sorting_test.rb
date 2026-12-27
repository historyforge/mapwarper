require 'test_helper'

class ListSortingTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  test 'user disk usage and group member timestamps are sortable' do
    admin = create(:admin, disk_usage: 200)
    admin.roles << Role.create!(name: 'super user')
    member = create(:user, disk_usage: 100, created_at: 2.days.ago)
    group = Group.create!(name: 'Alpine', creator: admin)
    group.users << [admin, member]
    sign_in admin
    get users_path, params: { sort_key: 'disk_usage', sort_order: 'asc' }
    assert_response :success
    assert_equal %w[user admin], css_select('.usertable tbody td:nth-child(3) a').map(&:text)
    get group_users_path(group), params: { sort_key: 'created_at', sort_order: 'asc' }
    assert_response :success
    assert_equal %w[user admin], css_select('.usertable tbody td:nth-child(3) a').map(&:text)
  end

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

  test 'group headers order by group name and creator login while preserving the latest-first default' do
    Group.create!(name: 'Alpine', creator: create(:user), updated_at: 1.day.ago)
    Group.create!(name: 'Birch', creator: create(:admin))

    get groups_path
    assert_response :success
    assert_equal %w[Birch Alpine], css_select('.usertable tbody td:first-child a').map(&:text)
    get groups_path, params: { sort_key: 'name', sort_order: 'asc' }
    assert_response :success
    assert_equal %w[Alpine Birch], css_select('.usertable tbody td:first-child a').map(&:text)
    get groups_path, params: { sort_key: 'creator', sort_order: 'desc' }
    assert_response :success
    assert_equal %w[Alpine Birch], css_select('.usertable tbody td:first-child a').map(&:text)
    get groups_path, params: { sort_key: 'creator', sort_order: 'asc' }
    assert_response :success
    assert_equal %w[Birch Alpine], css_select('.usertable tbody td:first-child a').map(&:text)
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
