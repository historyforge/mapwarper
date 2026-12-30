# frozen_string_literal: true

# A MultiPolygon in source pixels, measured from the upper left. Only the
# OpenLayers wire format uses a bottom-left origin. No geographic CRS applies.
class PixelMask
  class Invalid < StandardError; end
  class ProcessingError < StandardError; end

  NS = { 'wfs' => 'http://www.opengis.net/wfs', 'gml' => 'http://www.opengis.net/gml',
         'feature' => 'http://mapserver.gis.umn.edu/mapserver' }.freeze

  attr_reader :geometry

  def self.from_editor(xml, width:, height:)
    raise Invalid, 'A GML mask is required.' unless xml.is_a?(String) && xml.present?

    doc = Nokogiri::XML(xml) { |config| config.strict.nonet }
    raise Invalid, 'Mask document types are not supported.' if doc.internal_subset

    members = doc.xpath('/wfs:FeatureCollection/gml:featureMember', NS)
    if members.empty? || members.size != doc.root.element_children.size
      raise Invalid, 'Draw at least one polygon to apply a mask.'
    end

    polygons = members.map do |member|
      polygon = member
      %w[feature:features feature:geometry gml:Polygon].each do |tag|
        polygon = only_child(polygon, tag)
      end
      raise Invalid, 'Missing polygon boundary.' if polygon.element_children.empty?

      polygon.element_children.map.with_index do |boundary, index|
        expected = index.zero? ? 'outerBoundaryIs' : 'innerBoundaryIs'
        unless boundary.name == expected && boundary.namespace&.href == NS['gml']
          raise Invalid, 'Invalid polygon boundary.'
        end
        coordinates = only_child(only_child(boundary, 'gml:LinearRing'), 'gml:coordinates')
        unless coordinates.element_children.empty? && [nil, '.'].include?(coordinates['decimal']) &&
               [nil, ','].include?(coordinates['cs']) && [nil, ' '].include?(coordinates['ts'])
          raise Invalid, 'Expected space-separated X,Y coordinates.'
        end
        ring = coordinates.text.split.map do |pair|
          values = pair.split(',', -1).map { |value| Float(value, exception: false) }
          unless values.size == 2 && values.all? { |v| v && v.finite? }
            raise Invalid, 'Expected finite X,Y coordinates.'
          end
          [values.first, height - values.last]
        end
        raise Invalid, 'Mask rings must be closed polygons.' unless ring.size >= 4 && ring.first == ring.last

        ring
      end
    end
    mask = new('type' => 'MultiPolygon', 'coordinates' => polygons)
    mask.validate!(width, height)
    mask
  rescue Nokogiri::XML::SyntaxError
    raise Invalid, 'Malformed GML mask.'
  end

  def self.only_child(parent, tag)
    child = parent.at_xpath("./#{tag}", NS)
    raise Invalid, "Expected one #{tag} element." unless child && parent.element_children.one?

    child
  end
  private_class_method :only_child

  def initialize(geometry)
    @geometry = geometry
  end

  def validate!(width, height)
    # Validate the whole set, including overlaps between individually valid rings.
    valid = Map.with_connection do |db|
      db.select_value(<<~SQL)
        SELECT CASE WHEN ST_IsValid(shape, 0)
          THEN ST_Relate(shape, ST_MakeEnvelope(0, 0, #{Integer(width)}, #{Integer(height)}, 0), 'T********')
          ELSE false END
        FROM (SELECT ST_SetSRID(ST_GeomFromGeoJSON(#{db.quote(geometry.to_json)}), 0) AS shape) AS mask
      SQL
    end
    raise Invalid, 'Mask polygons must be valid and cover part of the image.' unless valid
  end

  # Emit only known geometry elements, never user-supplied XML or attributes.
  def gml(editor_height: nil)
    Nokogiri::XML::Builder.new do |xml|
      xml['wfs'].FeatureCollection(NS.transform_keys { |prefix| "xmlns:#{prefix}" }) do
        geometry.fetch('coordinates').each do |polygon|
          xml['gml'].featureMember do
            xml['feature'].features do
              xml['feature'].geometry do
                xml['gml'].Polygon do
                  polygon.each_with_index do |ring, index|
                    points = ring.map { |x, y| [x, editor_height ? editor_height - y : y].join(',') }
                    xml['gml'].public_send(index.zero? ? :outerBoundaryIs : :innerBoundaryIs) do
                      xml['gml'].LinearRing { xml['gml'].coordinates(points.join(' '), decimal: '.', cs: ',', ts: ' ') }
                    end
                  end
                end
              end
            end
          end
        end
      end
    end.to_xml
  end

  def verify_source!(source, width, height)
    info = JSON.parse(run('gdalinfo', '-json', '-nomd', '-noct', source))
    unless info.fetch('size') == [width, height] && info.fetch('bands').length >= 3
      raise Invalid, 'Masking requires the original image dimensions and at least three bands.'
    end
  end

  def rasterize(source, directory)
    raster = File.join(directory, 'masked.tif')
    FileUtils.copy_file(source, raster)
    run('gdal_rasterize', '-i', '-b', '1', '-b', '2', '-b', '3', '-burn', '17', '-burn', '17', '-burn', '17',
        write_gml(directory), '-l', 'features', raster)
    raster
  end

  def projected_geojson(points, directory, transform:)
    return nil if points.size < 3

    output = run('ogr2ogr', '-f', 'GeoJSON', '-s_srs', 'EPSG:4326', '-t_srs', 'EPSG:3857',
                 *transform, *points.flat_map(&:gdal_array), '/vsistdout/', write_gml(directory))
    features = JSON.parse(output).fetch('features')
    polygons = features.map { |feature| feature['geometry'] }
    complete = polygons.all? { |p| p && p['type'] == 'Polygon' && p['coordinates'].present? }
    unless complete && polygons.size == geometry.fetch('coordinates').size
      raise ProcessingError, 'Incomplete projected mask from ogr2ogr.'
    end
    validate_projection!(polygons)
    output
  end

  private

  # A fit can fold a valid source ring or make separate polygons overlap.
  # Check the entire mask in the Web Mercator coordinates the viewer receives.
  def validate_projection!(polygons)
    shape = { type: 'MultiPolygon', coordinates: polygons.map { |p| p.fetch('coordinates') } }
    reason = Map.with_connection do |db|
      db.select_value(<<~SQL)
        SELECT reason
        FROM ST_IsValidDetail(ST_SetSRID(ST_GeomFromGeoJSON(#{db.quote(shape.to_json)}), 3857))
        WHERE NOT valid
      SQL
    end
    raise Invalid, "Invalid projected mask (#{reason}). Check the crop and control points." if reason
  end

  def write_gml(directory)
    path = File.join(directory, 'mask.gml')
    File.write(path, gml)
    path
  end

  def run(tool, *args)
    out, err, status = Open3.capture3("#{GDAL_PATH}#{tool}", *args)
    # GDAL can report a topology error and still exit successfully.
    unless status.success? && !err.match?(/^ERROR\b/)
      raise ProcessingError, "#{tool} failed (#{status}): #{err} #{out}"
    end
    Rails.logger.warn(err) if err.present?
    out
  end
end
