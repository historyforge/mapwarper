require 'open3'
require 'tmpdir'

class RectifiedTiff
  class Error < StandardError; end

  FACTORS = %w[2 4 8 16 32 64].freeze

  Inspection = Data.define(:base, :overview_problem)

  def initialize(path)
    @path = path
  end

  def build_overviews!
    run('gdaladdo', '-r', 'average', @path, *FACTORS)
    result = inspect_pixels!
    raise Error, result.overview_problem if result.overview_problem

    result
  end

  # A successful gdalinfo exit does not guarantee a successful read. GDAL
  # reports a failed checksum as -1. Zero is valid, including for empty tiles.
  def inspect_pixels!
    raise Error, "Missing rectified TIFF: #{@path}" unless File.file?(@path)

    output, stderr = run('gdalinfo', '-json', '-nomd', '-noct', '-checksum', @path)
    info = JSON.parse(output)
    bands = info.fetch('bands')
    unless info.fetch('driverShortName') == 'GTiff' && info.fetch('files') == [@path] &&
           bands.map { |band| band.fetch('colorInterpretation') } == %w[Red Green Blue Alpha]
      raise Error, "Expected a standalone RGBA GeoTIFF: #{@path}"
    end
    checksums = bands.map { |band| band.fetch('checksum') }
    if checksums.any?(&:negative?)
      raise Error, "Unreadable full-resolution pixels in #{@path}: #{stderr}"
    end

    base = [info.fetch('size'), info.fetch('coordinateSystem'), info.fetch('geoTransform'), checksums]
    problem = overview_problem(info, stderr)
    raise Error, stderr if stderr.match?(/^ERROR/) && !problem

    Inspection.new(base, problem)
  end

  def repair!
    original = inspect_pixels!
    return :healthy unless original.overview_problem

    Dir.mktmpdir('overviews-', File.dirname(@path)) do |dir|
      staged = File.join(dir, 'rectified.tif')
      FileUtils.cp(@path, staged)
      run('gdaladdo', '-clean', staged)
      rebuilt = RectifiedTiff.new(staged).build_overviews!
      raise Error, "Base raster changed during repair of #{@path}" unless rebuilt.base == original.base

      File.rename(staged, @path)
    end
    :repaired
  end

  private

  def overview_problem(info, stderr)
    levels = FACTORS.map { |factor| info.fetch('size').map { |n| n.ceildiv(factor.to_i) } }.uniq
    info.fetch('bands').each do |band|
      overviews = band.fetch('overviews', [])
      unless overviews.map { |level| level.fetch('size') } == levels
        return "Missing or incorrect overview levels on band #{band.fetch('band')}"
      end

      bad = overviews.find { |level| level.fetch('checksum').negative? }
      return "Unreadable #{bad.fetch('size').join('x')} overview on band #{band.fetch('band')}: #{stderr}" if bad
    end
    nil
  end

  def run(tool, *args)
    output, error, status = Open3.capture3({ 'GDAL_PAM_ENABLED' => 'NO' }, "#{GDAL_PATH}#{tool}", *args)
    unless status.success? && (tool == 'gdalinfo' || !error.match?(/^ERROR/))
      raise Error, "#{tool} failed for #{@path} (#{status}): #{error}"
    end

    Rails.logger.warn(error) if error.present?
    [output, error]
  end
end
