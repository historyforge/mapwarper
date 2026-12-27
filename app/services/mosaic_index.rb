require 'open3'
require 'tmpdir'

class MosaicIndex
  class Error < StandardError; end

  EXTENSIONS = %w[shp shx dbf prj qix cpg].freeze
  REQUIRED = %w[shp shx dbf].freeze

  def initialize(path)
    @base = path.delete_suffix('.shp')
  end

  def present?
    EXTENSIONS.any? { |ext| File.exist?("#{@base}.#{ext}") }
  end

  def complete?
    REQUIRED.all? { |ext| File.file?("#{@base}.#{ext}") }
  end

  def delete
    EXTENSIONS.each do |ext|
      path = "#{@base}.#{ext}"
      File.delete(path) if File.exist?(path)
    end
  end

  # gdaltindex can exit successfully after skipping an input. Verify the
  # staged shapefile before replacing any part of the serving index.
  def build(paths)
    run('gdaltindex', '-write_absolute_path', "#{@base}.shp", *paths)
    raise Error, "Incomplete index for #{@base}" unless complete?

    entries, extent = read
    unless entries.sort == paths.sort
      raise Error, "Index #{@base} does not match its sheets. Missing #{paths - entries}, unexpected #{entries - paths}"
    end
    extent
  end

  def install(destination)
    EXTENSIONS.each do |ext|
      source = "#{@base}.#{ext}"
      target = destination.delete_suffix('.shp') + ".#{ext}"
      if File.exist?(source)
        File.rename(source, target)
      elsif File.exist?(target)
        File.delete(target)
      end
    end
  end

  def read
    output = run('ogrinfo', '-ro', '-json', '-features', "#{@base}.shp")
    layer = JSON.parse(output).fetch('layers').fetch(0)
    entries = layer.fetch('features').map { |feature| feature.fetch('properties').fetch('location') }
    extent = layer.fetch('geometryFields').fetch(0).fetch('extent')
    [entries, extent]
  end

  private

  def run(*command)
    output, error, status = Open3.capture3(*command)
    raise Error, "#{command.first} failed for #{@base} (#{status}): #{error} #{output}" unless status.success?
    output
  end
end
