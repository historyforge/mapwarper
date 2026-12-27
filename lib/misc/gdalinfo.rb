class RasterBoundsError < StandardError; end

def get_raster_extents(filename)
  output, error, status = Open3.capture3("#{GDAL_PATH}gdalinfo", "-json", filename)
  raise RasterBoundsError, "gdalinfo failed for #{filename}: #{error}" unless status.success?

  info = JSON.parse(output)
  transform = info["geoTransform"]
  unless transform && transform[2].zero? && transform[4].zero?
    raise RasterBoundsError, "Missing or rotated geotransform for #{filename}"
  end

  corners = info.fetch("cornerCoordinates")
  west, south = corners.fetch("lowerLeft")
  east, north = corners.fetch("upperRight")
  unless valid_geographic_bounds?([west, south, east, north])
    raise RasterBoundsError, "Invalid geographic bounds for #{filename}: #{corners.inspect}"
  end
  [west, south, east, north]
end

def valid_geographic_bounds?(values)
  west, south, east, north = values
  values.size == 4 && -180 <= west && west < east && east <= 180 &&
    -90 <= south && south < north && north <= 90
end

def raster_bands_count(filename)
  stdin, stdout, sterr = Open3::popen3("#{GDAL_PATH}gdalinfo", "#{filename}")
  info = stdout.readlines
  bands = info.select{|line| line.encode("utf-8", replace: nil).match(/^Band\s\d/) }

  bands.size
end

def has_palette_colortable?(filename)
  stdin, stdout, sterr = Open3::popen3("#{GDAL_PATH}gdalinfo", "#{filename}")
  info = stdout.readlines
  bands = info.select{|line| line.encode("utf-8", replace: nil).match(/^Band\s\d/) }
  first_band = bands.first

  first_band.include?("ColorInterp=Palette")
end

