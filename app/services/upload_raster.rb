require 'open3'

module UploadRaster
  class Error < StandardError; end

  private

  def run(tool, *args)
    output, error, status = Open3.capture3("#{GDAL_PATH}#{tool}", *args)
    raise Error, "#{tool} failed (#{status}): #{error} #{output}" if !status.success? || error.match?(/^ERROR/)

    Rails.logger.warn(error) if error.present?
    output
  end

  def inspect_raster(path, *options)
    JSON.parse(run('gdalinfo', '-json', '-nomd', '-noct', *options, path))
  end
end
