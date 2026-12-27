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

def raster_bands(filename)
  # JPEG comments may contain arbitrary bytes. Only request the raster structure.
  output, error, status = Open3.capture3("#{GDAL_PATH}gdalinfo", "-json", "-nomd", "-noct", filename)
  raise "gdalinfo failed for #{filename}: #{error}" unless status.success?

  bands = JSON.parse(output).fetch("bands")
  raise "No raster bands in #{filename}" if bands.empty?

  bands
end
