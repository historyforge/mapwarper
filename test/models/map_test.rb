require 'test_helper'
require 'support/overview_short_write'


class MapTest < ActiveSupport::TestCase
  include OverviewShortWrite
 
  setup do
    @map = FactoryBot.create(:available_map)
    
    FactoryBot.create(:gcp_1, :map => @map)
    FactoryBot.create(:gcp_2, :map => @map)
    FactoryBot.create(:gcp_3, :map => @map)
  end
  
  teardown do
    delete_created_images(@map)
  end
    
  test "be valid" do
    assert @map.valid?
  end

  test "can have gcps" do
    gcps_count = @map.gcps.count
    assert_equal 3, gcps_count
  end
  
  test 'insufficient hard points reject the selected order before starting GDAL' do
    Open3.expects(:capture3).never
    error = assert_raises(Map::InsufficientControlPoints) { @map.warp!('-rn', '-order 2') }
    assert_equal 'This transformation needs at least 6 control points. Add 3 more.', error.message
  end

  test "rectification persists the raster, geographic bounds, and bounds audit" do
    assert_equal :available, @map.status
    assert_not File.exist?(@map.warped_filename)

    Map.with_auditing { @map.warp!('-rn', '', false) }

    assert_equal :warped, @map.reload.status
    assert File.file?(@map.warped_filename)
    assert @map.rectified_at.present?
    polygon = @map.bbox_geom
    assert polygon, 'Rectification must persist its PostGIS bounds'
    assert_equal 4326, polygon.srid
    assert Map.where(id: @map.id).where('ST_IsValid(bbox_geom) AND ST_Area(bbox_geom) > 0').exists?
    covered_points = @map.gcps.joins(:map).where(<<~SQL)
      ST_Covers(maps.bbox_geom, ST_SetSRID(ST_MakePoint(gcps.lon, gcps.lat), ST_SRID(maps.bbox_geom)))
    SQL
    assert_equal 3, covered_points.count

    audit = @map.audits.reorder(version: :desc).first!
    assert_equal 'update', audit.action
    assert_equal [nil, @map.bbox], audit.audited_changes.fetch('bbox')
    previous_geometry, audited_geometry = audit.audited_changes.fetch('bbox_geom')
    assert_nil previous_geometry
    assert_equal polygon.srid, audited_geometry.srid
    assert_equal polygon.num_interior_rings, audited_geometry.num_interior_rings
    assert_equal polygon.exterior_ring.points.map { |point| [point.x, point.y] },
                 audited_geometry.exterior_ring.points.map { |point| [point.x, point.y] }
  end

  test 'rectification rejects truncated overviews even when gdaladdo exits successfully' do
    assert @map.warp!('-rn', '', false)
    @map.update!(status: :published)
    original = File.binread(@map.warped_filename)
    before = @map.reload.attributes.slice('status', 'rectified_at', 'bbox', 'updated_at')

    with_overview_short_write do
      refute @map.warp!('-rn', '', false)
    end

    assert_equal original, File.binread(@map.warped_filename)
    assert_equal before, @map.reload.attributes.slice(*before.keys)
  end

  test "map and control point audits preserve decimal coordinates" do
    latitude = BigDecimal('58.3801234567')
    longitude = BigDecimal('26.7371234567')

    assert_difference -> { @map.audits.count }, 1 do
      Map.with_auditing { @map.update!(metadata_lat: latitude, metadata_lon: longitude) }
    end
    changes = @map.audits.reorder(version: :desc).first!.audited_changes
    assert_equal [nil, latitude], changes.fetch('metadata_lat')
    assert_equal [nil, longitude], changes.fetch('metadata_lon')
    assert_equal [latitude, longitude], [@map.reload.metadata_lat, @map.metadata_lon]

    point = Gcp.with_auditing do
      @map.gcps.create!(x: 40, y: 25, lat: latitude, lon: longitude)
    end
    changes = point.audits.find_by!(action: 'create').audited_changes
    assert_equal latitude, changes.fetch('lat')
    assert_equal longitude, changes.fetch('lon')
    assert_equal [latitude, longitude], [point.reload.lat, point.lon]
  end
  
  test "cannot have two maps with the same filename" do
    assert_raise ActiveRecord::RecordInvalid do
      @copymap = FactoryBot.create(:available_map, :title =>"copied")
    end
  end

  test "converts mask to geojson" do
    FileUtils.cp(Rails.root.join('test/fixtures/data/test.gml'), @map.masking_file_gml)
    @map.mask!

    assert_not_nil @map.mask_geojson
    json = JSON.parse(@map.mask_geojson)
    assert_equal "FeatureCollection", json["type"]
  ensure
    FileUtils.rm_f([@map.masked_src_filename, @map.masking_file_gml, @map.masking_file_gfs])
  end

  test "Paperclip cleans filenames" do
    @file = Tempfile.new(["filename","png"])
    @file.stubs(:original_filename).returns("Dublin-P;ettigr ew_Oul'[ton_(ca1850).png")
    map = Map.new
    map.upload = @file
 
    assert_equal "Dublin-P_ettigr_ew_Oul__ton__ca1850_.png", map.upload.original_filename
 
    @file.unlink
  end

  private 
  
  def delete_created_images(map)
    if File.exist?(map.temp_filename)
      #puts "deleted temp #{map.temp_filename}"
      File.delete(map.temp_filename)
    end
    if File.exist?(map.warped_filename)
      # puts "Deleted Map warped #{map.warped_filename}"
      File.delete(map.warped_filename)
    end
    if File.exist?(map.warped_png_filename)
      #  puts "deleted warped png #{map.warped_png_filename}"
      File.delete(map.warped_png_filename)
    end
    if File.exist?(map.warped_png_filename+".aux.xml")
      # puts "deleted warped png #{map.warped_png_filename+".aux.xml"}"
      File.delete(map.warped_png_filename+".aux.xml")
    end
  end
  
end
