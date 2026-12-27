require 'test_helper'

class RectificationPointsTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    sign_in create(:admin)
    @map = create(:available_map)
  end

  teardown do
    FileUtils.rm_f([@map.warped_filename, @map.masked_src_filename, @map.masking_file_gml,
                    @map.masking_file_gml + '.ol', @map.masking_file_gfs])
  end

  # Nested triangular grids give independent polynomial terms at each order.
  POINTS = [[0, 0], [90, 0], [0, 60], [30, 0], [0, 20], [30, 20],
            [60, 0], [0, 40], [60, 20], [30, 40]].freeze

  { 'auto' => 3, 'p1' => 3, 'p2' => 6, 'p3' => 10, 'tps' => 3 }.each do |method, minimum|
    test "#{method} rejects one short on both routes and rectifies with exactly #{minimum} hard points" do
      POINTS.first(minimum - 1).each { |xy| add_point(xy) }
      final = add_point(POINTS.fetch(minimum - 1), soft: true)
      params = { transform_options: method }
      message = "This transformation needs at least #{minimum} control points. Add 1 more."

      post rectify_map_path(@map, format: :json), params: params
      assert_response :ok
      assert_equal({ 'stat' => 'fail', 'message' => message }, response.parsed_body)
      assert_not MyMap.exists?(map_id: @map.id)

      patch "/api/v1/maps/#{@map.id}/rectify.json", params: params, as: :json
      assert_response :unprocessable_entity
      assert_equal({ 'title' => 'Not enough gcps', 'detail' => message }, response.parsed_body.fetch('errors').sole)
      assert_equal :available, @map.reload.status
      assert_not File.exist?(@map.warped_filename)

      final.update!(soft: false)
      patch "/api/v1/maps/#{@map.id}/rectify.json", params: params, as: :json
      assert_response :ok
      assert_equal 'warped', response.parsed_body.dig('data', 'attributes', 'status')
      assert File.size?(@map.warped_filename)
    end
  end

  test 'five points cannot replace an existing warp with a third-order fit' do
    POINTS.first(5).each { |xy| add_point(xy) }
    post rectify_map_path(@map, format: :json), params: { transform_options: 'p1' }
    assert_equal 'ok', response.parsed_body.fetch('stat')
    previous = File.binread(@map.warped_filename)
    timestamp = @map.reload.rectified_at

    patch "/api/v1/maps/#{@map.id}/rectify.json", params: { transform_options: 'p3' }, as: :json
    assert_response :unprocessable_entity
    assert_equal 'This transformation needs at least 10 control points. Add 5 more.',
                 response.parsed_body.fetch('errors').sole.fetch('detail')
    assert_equal timestamp, @map.reload.rectified_at
    assert_equal previous, File.binread(@map.warped_filename)
  end

  test 'combined requests retain the mask and report that rectification needs more points' do
    POINTS.first(5).each { |xy| add_point(xy) }
    params = { transform_options: 'p2', output: File.read(Rails.root.join('test/fixtures/data/test.gml.ol')) }
    message = 'This transformation needs at least 6 control points. Add 1 more.'

    post save_mask_and_warp_map_path(@map, format: :json), params: params
    assert_response :ok
    assert_equal({ 'stat' => 'fail', 'message' => "Map masked. #{message}" }, response.parsed_body)
    assert_equal :masked, @map.reload.mask_status
    assert File.size?(@map.masked_src_filename)

    patch "/api/v1/maps/#{@map.id}/mask_crop_rectify.json", params: params, as: :json
    assert_response :unprocessable_entity
    assert_equal message, response.parsed_body.fetch('errors').sole.fetch('detail')
    assert_equal :available, @map.reload.status
    assert_not File.exist?(@map.warped_filename)
  end

  private

  def add_point((x, y), soft: false)
    @map.gcps.create!(x: x, y: y, lon: -76.5 + x / 1000.0, lat: 42.4 - y / 1000.0, soft: soft)
  end
end
