require 'open3'
require 'tmpdir'

class SourceTiff
  class Error < StandardError; end
  OVERVIEWS = %w[2 4 8 16 32 64].freeze

  def initialize(source)
    @source = source
  end

  def install(destination)
    info = inspect_raster(@source)
    size = output_size(*info.fetch('size'))
    Dir.mktmpdir('upload-', File.dirname(destination)) do |dir|
      staged = File.join(dir, 'source.tif')
      run('gdal_translate', '-of', 'GTiff', *rgb_options(info.fetch('bands')),
          '-outsize', *size.map(&:to_s), '-co', 'COMPRESS=DEFLATE', '-co', 'PHOTOMETRIC=RGB',
          '-co', 'PROFILE=BASELINE', @source, staged)
      run('gdaladdo', '-r', 'average', staged, *OVERVIEWS)
      verify(staged, size)
      File.rename(staged, destination)
    end
    size
  end

  private

  def run(tool, *args)
    output, error, status = Open3.capture3("#{GDAL_PATH}#{tool}", *args)
    raise Error, "#{tool} failed (#{status}): #{error} #{output}" unless status.success?

    Rails.logger.warn(error) if error.present?
    output
  end

  def inspect_raster(path, *options)
    JSON.parse(run('gdalinfo', '-json', '-nomd', '-noct', *options, path))
  end

  def output_size(width, height)
    largest = [width, height].max
    return [width, height] unless defined?(MAX_DIMENSION) && largest > MAX_DIMENSION

    [width, height].map { |dimension| [dimension * MAX_DIMENSION / largest, 1].max }
  end

  def rgb_options(bands)
    case bands.length
    when 1, 2
      return %w[-expand rgb] if bands.first.fetch('colorInterpretation') == 'Palette'

      # Duplicate the gray channel without modifying the uploaded original.
      %w[-b 1 -b 1 -b 1]
    when 3, 4
      %w[-b 1 -b 2 -b 3]
    else
      raise Error, "Unsupported raster with #{bands.length} bands"
    end
  end

  def verify(path, size)
    info = inspect_raster(path, '-checksum')
    bands = info.fetch('bands')
    unless info.fetch('driverShortName') == 'GTiff' && info.fetch('size') == size &&
           bands.map { |band| band.fetch('colorInterpretation') } == %w[Red Green Blue]
      raise Error, "Expected an RGB TIFF of size #{size.inspect}"
    end

    levels = OVERVIEWS.map(&:to_i).map { |factor| size.map { |n| (n + factor - 1) / factor } }.uniq
    bands.each do |band|
      overviews = band.fetch('overviews')
      unless overviews.map { |level| level.fetch('size') } == levels &&
             [band, *overviews].all? { |item| item.fetch('checksum') >= 0 }
        raise Error, "Invalid raster data or overviews for band #{band.fetch('band')}"
      end
    end
  end
end
