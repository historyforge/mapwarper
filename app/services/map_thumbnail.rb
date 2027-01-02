require 'tmpdir'

class MapThumbnail
  include UploadRaster

  MAX_EDGE = 100

  def initialize(source, width, height)
    @source = source
    longest = [width, height, MAX_EDGE].max
    @size = [width, height].map { |n| [(n * MAX_EDGE).fdiv(longest).round, 1].max }
  end

  def generate
    Dir.mktmpdir('thumbnail-') do |dir|
      path = File.join(dir, 'thumb.png')
      run('gdal_translate', '-q', '-strict', '-of', 'PNG', '-ovr', 'AUTO', '-r', 'lanczos',
          '-outsize', *@size.map(&:to_s), '-mask', 'none', '-a_nodata', 'none', @source, path)
      info = inspect_raster(path, '-checksum')
      bands = info.fetch('bands')
      unless info.fetch('driverShortName') == 'PNG' && info.fetch('size') == @size &&
             info.fetch('files') == [path] &&
             bands.map { |band| band.fetch('colorInterpretation') } == %w[Red Green Blue] &&
             bands.all? { |band| band.fetch('checksum') >= 0 }
        raise Error, "Expected a standalone RGB PNG of size #{@size.inspect} for #{@source}"
      end

      File.open(path, 'rb') { |png| yield png }
    end
  end
end
