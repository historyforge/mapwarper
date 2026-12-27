require 'test_helper'
require 'tmpdir'

class SourceUploadTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @user = create(:admin)
    @bytes = File.binread(Rails.root.join('test/fixtures/data/100x70map.png'))
    @recovery = Dir.mktmpdir
    @previous = ENV['MAPWARPER_FAILED_UPLOADS']
    ENV['MAPWARPER_FAILED_UPLOADS'] = @recovery
  end

  teardown do
    ENV['MAPWARPER_FAILED_UPLOADS'] = @previous
    FileUtils.remove_entry(@recovery)
  end

  test 'title-only creation remains supported without advertising a raster' do
    create_via_api({})
    assert_response :created
    assert_equal 'unloaded', response.parsed_body.dig('data', 'attributes', 'status')
    map = Map.find(response.parsed_body.dig('data', 'id'))
    assert_equal :unloaded, map.status
    assert_nil map.filename
    get map_path(map)
    assert_response :success
    assert_select '#metadata-only', /No image was supplied/
    assert_select '#loading', count: 0
  end

  test 'a failed remote request cannot become a metadata-only map' do
    url = 'https://example.com/missing.jpg'
    stub_request(:get, url).to_return(status: 404)
    assert_no_difference 'Map.count' do
      create_via_api(upload_url: url)
    end
    assert_response :unprocessable_entity
    assert_includes response.parsed_body.fetch('errors').first.fetch('detail'), 'inaccessible'
  end

  test 'a real API upload produces a readable three-band TIFF with internal overviews' do
    create_via_api(encoded_scan)
    assert_response :created
    map = Map.find(response.parsed_body.dig('data', 'id'))
    assert_equal :available, map.status
    assert_equal [100, 70], [map.width, map.height]
    assert File.file?(map.upload.path(:thumb))
    refute File.exist?(map.upload.path)
    data, error, status = Open3.capture3('gdalinfo', '-json', '-checksum', map.unwarped_filename)
    assert status.success?, error
    raster = JSON.parse(data)
    assert_equal 'GTiff', raster.fetch('driverShortName')
    assert_equal [100, 70], raster.fetch('size')
    assert_equal %w[Red Green Blue], raster.fetch('bands').pluck('colorInterpretation')
    raster.fetch('bands').each do |band|
      assert_operator band.fetch('checksum'), :>, 0
      assert_equal [50, 35], band.fetch('overviews').first.fetch('size')
    end
  end

  test 'a missing source directory fails the HTML upload and preserves the original bytes' do
    sign_in @user
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'missing-dir.png')
      File.binwrite(path, @bytes)
      with_source_directory(File.join(dir, 'missing')) do
        assert_no_difference 'Map.count' do
          post maps_path, params: { map: { title: 'Test scan', upload: Rack::Test::UploadedFile.new(path, 'image/png') } }
        end
      end
    end
    assert_response :unprocessable_entity
    assert_select '#error_explanation', /source TIFF/
    assert_recovered
  end

  test 'a GDAL translation error reports failure and leaves no partial source' do
    Dir.mktmpdir do |dir|
      with_source_directory(dir) do
        previous = ENV['GDAL_SKIP']
        ENV['GDAL_SKIP'] = 'GTiff'
        assert_no_difference 'Map.count' do
          create_via_api(encoded_scan)
        end
      ensure
        ENV['GDAL_SKIP'] = previous
      end
      assert_empty Dir.children(dir)
    end
    assert_response :unprocessable_entity
    assert_includes response.parsed_body.fetch('errors').first.fetch('detail'), 'source TIFF'
    assert_recovered
  end

  test 'grayscale and palette scans become RGB without changing source pixels' do
    Dir.mktmpdir do |dir|
      %w[gray palette].each do |kind|
        path = File.join(dir, "#{kind}.png")
        color = kind == 'gray' ? 'gray(40%)' : '#285078'
        type = kind == 'gray' ? '0' : '3'
        system('convert', '-size', '63x41', "xc:#{color}", '-define', "png:color-type=#{type}", path, exception: true)
        map = File.open(path, 'rb') { |file| Map.create!(title: kind, upload: file) }
        assert_equal :available, map.reload.status
        pixel, error, status = Open3.capture3('gdallocationinfo', '-valonly', map.unwarped_filename, '30', '20')
        assert status.success?, error
        assert_equal(kind == 'gray' ? [102, 102, 102] : [40, 80, 120], pixel.lines.map(&:to_i))
      end
    end
  end

  test 'a rolled back create removes the generated TIFF' do
    path = nil
    Map.transaction(requires_new: true) do
      map = Map.create!(title: 'Rolled back', **encoded_scan)
      path = map.unwarped_filename
      assert File.file?(path)
      raise ActiveRecord::Rollback
    end
    refute File.exist?(path)
    refute Map.exists?(title: 'Rolled back')
  end

  test 'a failed overview command preserves the upload and publishes nothing' do
    Dir.mktmpdir do |dir|
      bin = File.join(dir, 'bin')
      Dir.mkdir(bin)
      %w[gdalinfo gdal_translate].each do |name|
        executable = ENV.fetch('PATH').split(File::PATH_SEPARATOR).map { |d| File.join(d, name) }.find { |f| File.executable?(f) }
        File.symlink(executable, File.join(bin, name))
      end
      # The overview process fails without printing a diagnostic.
      File.symlink('/usr/bin/false', File.join(bin, 'gdaladdo'))
      original = GDAL_PATH
      Object.send(:remove_const, :GDAL_PATH)
      Object.const_set(:GDAL_PATH, "#{bin}/")
      with_source_directory(dir) do
        assert_no_difference 'Map.count' do
          create_via_api(encoded_scan)
        end
      end
      assert_equal ['bin'], Dir.children(dir)
      assert_response :unprocessable_entity
      assert_recovered
    ensure
      Object.send(:remove_const, :GDAL_PATH)
      Object.const_set(:GDAL_PATH, original)
    end
  end

  test 'a filename without image data does not create a map' do
    assert_no_difference 'Map.count' do
      create_via_api(upload_file_name: 'orphan.png')
    end
    assert_response :unprocessable_entity
  end

  test 'an update cannot bypass conversion by replacing just the attachment' do
    create_via_api(encoded_scan)
    assert_response :created
    map = Map.find(response.parsed_body.dig('data', 'id'))
    original = map.filename
    patch "/api/v1/maps/#{map.id}.json", as: :json,
          params: { data: { type: 'maps', attributes: encoded_scan.merge(upload_file_name: 'replacement.png') } },
          headers: { 'X-User-Id' => @user.id.to_s, 'X-User-Token' => @user.authentication_token }
    assert_response :unprocessable_entity
    assert_equal 'scan.png', map.reload.upload_file_name
    assert_equal original, map.filename
    assert File.file?(map.unwarped_filename)
  end

  private

  def create_via_api(attrs)
    post '/api/v1/maps.json', as: :json,
         params: { data: { type: 'maps', attributes: { title: 'Test scan' }.merge(attrs) } },
         headers: { 'X-User-Id' => @user.id.to_s, 'X-User-Token' => @user.authentication_token }
  end

  def encoded_scan
    { upload: "data:image/png;base64,#{Base64.strict_encode64(@bytes)}", upload_file_name: 'scan.png' }
  end

  def assert_recovered
    assert_equal 1, Dir.children(@recovery).size
    assert_equal @bytes, File.binread(File.join(@recovery, Dir.children(@recovery).first))
  end

  def with_source_directory(path)
    original = SRC_MAPS_DIR
    Object.send(:remove_const, :SRC_MAPS_DIR)
    Object.const_set(:SRC_MAPS_DIR, path)
    yield
  ensure
    Object.send(:remove_const, :SRC_MAPS_DIR)
    Object.const_set(:SRC_MAPS_DIR, original)
  end
end
