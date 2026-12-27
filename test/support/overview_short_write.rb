module OverviewShortWrite
  # Let GDAL finish normally, then cut the last tile short without changing
  # the exit status. Leave the separate gdaladdo -clean operation untouched.
  def with_overview_short_write
    path = ENV.fetch('PATH')
    executable = path.split(File::PATH_SEPARATOR).map { |dir| File.expand_path('gdaladdo', dir) }
                     .find { |file| File.executable?(file) }
    assert executable, 'gdaladdo is required'

    Dir.mktmpdir do |dir|
      tool = File.join(dir, 'gdaladdo')
      File.write(tool, <<~RUBY_SCRIPT)
        #!#{RbConfig.ruby}
        system(#{executable.inspect}, *ARGV, exception: true)
        unless ARGV.first == '-clean'
          raster = ARGV.fetch(2)
          File.truncate(raster, File.size(raster) - 50)
          File.write(File.join(__dir__, 'truncated'), raster)
        end
      RUBY_SCRIPT
      File.chmod(0o755, tool)
      begin
        ENV['PATH'] = "#{dir}#{File::PATH_SEPARATOR}#{path}"
        yield
        assert File.file?(File.join(dir, 'truncated')), 'Expected a successful but incomplete overview write'
      ensure
        ENV['PATH'] = path
      end
    end
  end
end
