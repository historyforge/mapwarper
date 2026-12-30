require 'test_helper'

class RectificationPointsTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    sign_in create(:admin)
    @map = create(:available_map)
  end

  teardown do
    FileUtils.rm_f(@map.warped_filename)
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
    params = { transform_options: 'p2', output: File.read(Rails.root.join('test/fixtures/data/rectangle.gml.ol')) }
    message = 'This transformation needs at least 6 control points. Add 1 more.'

    post save_mask_and_warp_map_path(@map, format: :json), params: params
    assert_response :ok
    assert_equal({ 'stat' => 'fail', 'message' => "Map masked. #{message}" }, response.parsed_body)
    assert_equal :masked, @map.reload.mask_status
    assert @map.applied_mask.present?
    refute File.exist?(@map.unwarped_filename + '_masked')

    patch "/api/v1/maps/#{@map.id}/mask_crop_rectify.json", params: params, as: :json
    assert_response :unprocessable_entity
    assert_equal message, response.parsed_body.fetch('errors').sole.fetch('detail')
    assert_equal :available, @map.reload.status
    assert_not File.exist?(@map.warped_filename)
  end

  test 'rectification uses the applied polygon while the editor sees the latest draft' do
    POINTS.first(3).each { |xy| add_point(xy) }
    xml = File.read(Rails.root.join('test/fixtures/data/rectangle.gml.ol'))
    @map.save_mask(xml, apply: true)
    @map.save_mask(xml.gsub('20,', '65,'))
    get "/mapimages/#{@map.id}.gml.ol"
    assert_response :ok
    assert_equal @map.reload.draft_mask, PixelMask.from_editor(response.body, width: 100, height: 70).geometry
    patch "/api/v1/maps/#{@map.id}/rectify.json", params: { use_mask: true }, as: :json
    assert_response :ok
    assert_equal 255, alpha_at(50, 35)
    assert_equal 0, alpha_at(50, 15)
    refute File.exist?(@map.unwarped_filename + '_masked')
  end

  # The bottom row's offsets sum to zero and have zero first moment, so
  # the affine fit is unchanged. A spline passes through the shifted corner.
  { 'p1' => 20, 'tps' => 26 }.each do |method, west|
    test "#{method} projects the display mask with the selected raster transform" do
      [10, 35, 60].each do |y|
        { 20 => 6, 50 => -12, 80 => 6 }.each do |x, shift|
          point = add_point([x, y])
          point.update!(lon: point.lon + shift / 1000.0) if y == 60
        end
      end
      @map.save_mask(File.read(Rails.root.join('test/fixtures/data/rectangle.gml.ol')), apply: true)
      patch "/api/v1/maps/#{@map.id}/rectify.json",
            params: { use_mask: true, transform_options: method }, as: :json
      assert_response :ok

      # The first vertex is (20, 60) in top-left source pixels.
      feature = JSON.parse(@map.reload.mask_geojson).fetch('features').sole
      easting = feature.fetch('geometry').fetch('coordinates').sole.first.first
      assert_in_delta 6_378_137 * (-76.5 + west / 1000.0) * Math::PI / 180, easting, 0.01
      # Sample across the edge one row above the corner. The TIFF's JPEG
      # compression also affects alpha, so require a 5% to 95% transition.
      assert_operator alpha_at(west - 2, 59), :<=, 255 * 0.05
      assert_operator alpha_at(west + 2, 59), :>=, 255 * 0.95
    end
  end

  test 'an unmigrated mask cannot silently produce an unmasked warp' do
    POINTS.first(3).each { |xy| add_point(xy) }
    @map.update_columns(mask_status: 2)
    patch "/api/v1/maps/#{@map.id}/rectify.json", params: { use_mask: true }, as: :json
    assert_response :unprocessable_entity
    refute File.exist?(@map.warped_filename)
  end

  test 'a rasterization error even with a successful exit preserves the prior warp and cleans up' do
    POINTS.first(3).each { |xy| add_point(xy) }
    @map.save_mask(File.read(Rails.root.join('test/fixtures/data/rectangle.gml.ol')), apply: true)
    assert @map.warp!('-rn', '')
    previous = File.binread(@map.warped_filename)
    timestamp = @map.rectified_at
    path = ENV.fetch('PATH')
    Dir.mktmpdir do |dir|
      tool = File.join(dir, 'gdal_rasterize')
      File.write(tool, <<~SCRIPT)
        #!#{RbConfig.ruby}
        ENV['PATH'] = #{path.inspect}
        system('gdal_rasterize', *ARGV, exception: true)
        File.write(File.join(__dir__, 'raster'), ARGV.last)
        warn 'ERROR 1: TopologyException'
      SCRIPT
      File.chmod(0o755, tool)
      begin
        ENV['PATH'] = "#{dir}#{File::PATH_SEPARATOR}#{path}"
        patch "/api/v1/maps/#{@map.id}/rectify.json", params: { use_mask: true }, as: :json
      ensure
        ENV['PATH'] = path
      end
      assert_response :internal_server_error
      refute File.exist?(File.dirname(File.read(File.join(dir, 'raster'))))
    end
    assert_equal previous, File.binread(@map.warped_filename)
    assert_equal timestamp, @map.reload.rectified_at
  end

  test 'a folded projected ring cannot replace a good warp through either route' do
    xml = File.read(Rails.root.join('test/fixtures/data/rectangle.gml.ol'))
    # The top edge keeps its orientation and the bottom edge reverses.
    # The affine fit still has positive scale, so it provides a good baseline.
    [0, 20, 60].product([10, 50, 90]).each do |y, x|
      point = add_point([x, y])
      point.update!(lon: point.lon - (x - 50) * y / 40_000.0)
    end
    # Automatic fitting folds this crop. A combined request must honor the
    # explicit affine fit even during its initial crop step.
    assert_raises(PixelMask::Invalid) { @map.save_mask(xml, apply: true) }
    post save_mask_and_warp_map_path(@map, format: :json), params: { output: xml, transform_options: 'p1' }
    assert_equal 'ok', response.parsed_body.fetch('stat')
    patch "/api/v1/maps/#{@map.id}/mask_crop_rectify.json",
          params: { output: xml, transform_options: 'p1' }, as: :json
    assert_response :ok
    previous = File.binread(@map.warped_filename)
    before = @map.reload.attributes.slice('mask_geojson', 'applied_mask', 'rectified_at', 'bbox', 'status')
    assert before.fetch('mask_geojson').present?

    params = { use_mask: true, transform_options: 'p2' }
    post rectify_map_path(@map, format: :json), params: params
    assert_equal 'fail', response.parsed_body.fetch('stat')
    assert_match(/Self-intersection/, response.parsed_body.fetch('message'))
    assert_equal before, @map.reload.attributes.slice(*before.keys)
    assert_equal previous, File.binread(@map.warped_filename)
    patch "/api/v1/maps/#{@map.id}/rectify.json", params: params, as: :json
    assert_response :unprocessable_entity
    assert_match(/Self-intersection/, response.parsed_body.fetch('errors').sole.fetch('detail'))
    assert_equal before, @map.reload.attributes.slice(*before.keys)
    assert_equal previous, File.binread(@map.warped_filename)
  end

  test 'crop preview rejects projected overlap between separate valid polygons' do
    # A quadratic with a minimum at x=40 projects the two disjoint strips
    # onto overlapping longitude ranges without folding either strip.
    [0, 30, 60].product([0, 40, 90]).each do |y, x|
      point = add_point([x, y])
      point.update!(lon: -76.5 + (x - 40)**2 / 40_000.0)
    end
    strips = [[5, 20], [55, 70]].map do |left, right|
      [[[left, 10], [right, 10], [right, 50], [left, 50], [left, 10]]]
    end
    xml = PixelMask.new('type' => 'MultiPolygon', 'coordinates' => strips).gml(editor_height: 70)
    @map.save_mask(xml)
    error = assert_raises(PixelMask::Invalid) { @map.mask! }
    assert_match(/projected mask/i, error.message)
    assert_equal strips, @map.reload.draft_mask.fetch('coordinates')
    assert_nil @map.applied_mask
    assert_nil @map.mask_geojson
  end

  private

  def alpha_at(x, y)
    out, err, status = Open3.capture3('gdallocationinfo', '-valonly', '-b', '4', '-geoloc',
                                     @map.warped_filename, (-76.5 + x / 1000.0).to_s, (42.4 - y / 1000.0).to_s)
    assert status.success?, err
    Integer(out)
  end

  def add_point((x, y), soft: false)
    @map.gcps.create!(x: x, y: y, lon: -76.5 + x / 1000.0, lat: 42.4 - y / 1000.0, soft: soft)
  end
end
