# Run through mapwarper-compose exec -T web bundle exec rails runner - on a new installation.
require 'net/http'
require 'open3'
require 'tmpdir'

abort 'This smoke test requires an empty rehearsal database' if Map.exists? || User.exists? || Layer.exists?
abort 'Expected the rehearsal configuration' unless ENV.fetch('BASE_URL') == 'localhost:18080'

Dir.mktmpdir do |dir|
  png = File.join(dir, "probe-#{SecureRandom.hex(6)}.png")
  system('gdal_create', '-of', 'PNG', '-outsize', '256', '256', '-bands', '3',
         '-burn', '200', '-burn', '100', '-burn', '50', png, exception: true)
  map = File.open(png, 'rb') { |file| Map.create!(title: 'Provisioning smoke test', upload: file) }
  begin
    raise 'Source TIFF missing' unless File.size?(map.unwarped_filename)
    [[0, 0], [256, 0], [0, 256]].each do |x, y|
      map.gcps.create!(x: x, y: y, lon: -2 + x / 64.0, lat: 2 - y / 64.0)
    end
    gml = <<~XML
      <wfs:FeatureCollection xmlns:wfs="http://www.opengis.net/wfs" xmlns:gml="http://www.opengis.net/gml" xmlns:feature="http://mapserver.gis.umn.edu/mapserver">
        <gml:featureMember><feature:features><feature:geometry>
          <gml:Polygon><gml:outerBoundaryIs><gml:LinearRing>
            <gml:coordinates>32,32 224,32 224,224 32,224 32,32</gml:coordinates>
          </gml:LinearRing></gml:outerBoundaryIs></gml:Polygon>
        </feature:geometry></feature:features></gml:featureMember>
      </wfs:FeatureCollection>
    XML
    map.save_mask(gml, apply: true)
    raise 'Rectification failed' unless map.warp!('-rn', '-order 1', true)
    raise 'Unexpected permanent masked file' if File.exist?(map.unwarped_filename + '_masked')

    query = URI.encode_www_form(SERVICE: 'WMS', VERSION: '1.1.1', REQUEST: 'GetMap', BBOX: '-2,-2,2,2',
                                SRS: 'EPSG:4326', WIDTH: 256, HEIGHT: 256, FORMAT: 'image/png', TRANSPARENT: 'TRUE')
    http = Net::HTTP.new('proxy', 80, nil)
    response = http.get("/maps/wms/#{map.id}?#{query}", 'Host' => ENV.fetch('BASE_URL'))
    raise "WMS failed (#{response.code}, #{response.content_type})" unless response.code == '200' && response.content_type == 'image/png'

    File.binwrite(png, response.body)
    [128, 8].each do |x|
      output, error, status = Open3.capture3('gdallocationinfo', '-valonly', png, x.to_s, '128')
      raise error unless status.success?
      pixel = output.lines.map { |v| Integer(v) }
      puts "WMS pixel at #{x},128 = #{pixel.inspect}"
      if x == 128
        raise 'Unexpected interior' unless pixel.size == 4 && pixel.last == 255 &&
          pixel.first(3).zip([200, 100, 50]).all? { |a, b| (a - b).abs <= 5 }
      else
        raise 'Expected transparent border' unless pixel.size == 4 && pixel.last.zero?
      end
    end
  ensure
    map.destroy!
  end
end
raise 'Probe records remain' if Map.exists? || Gcp.exists?
puts 'Upload, mask, warp, WMS and cleanup passed'
