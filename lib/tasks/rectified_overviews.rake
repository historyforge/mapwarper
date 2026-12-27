namespace :warper do
  desc 'Audit rectified TIFF overviews for explicit map IDs and confirm repairs (run with writers stopped)'
  task :repair_overviews, [:id] => :environment do |_, args|
    ids = args.to_a.map { |id| Integer(id, 10) }.uniq
    raise ArgumentError, 'Specify map IDs, e.g. warper:repair_overviews[534,1606]' if ids.empty?

    maps = Map.warped.where(id: ids).order(:id).to_a
    unknown = ids - maps.map(&:id)
    raise ArgumentError, "Missing or unrectified map IDs: #{unknown.join(', ')}" if unknown.any?

    candidates = maps.select do |map|
      problem = RectifiedTiff.new(map.warped_filename).inspect_pixels!.overview_problem
      puts "Map #{map.id} (#{map.title}): #{problem || 'healthy'}"
      problem
    end

    puts "#{candidates.size} maps selected for overview repair"
    next if candidates.empty?

    puts 'Rebuild these overviews? [y/N]'
    next unless STDIN.gets.to_s.strip.casecmp?('y')

    candidates.each do |map|
      map.with_lock do
        raise "Map #{map.id} is no longer rectified" unless map.warped_or_published? && map.map_type == :is_map

        result = RectifiedTiff.new(map.warped_filename).repair!
        if result == :repaired
          map.touch
          map.layers.order(:id).each(&:touch)
        end
        puts "Map #{map.id} (#{map.title}): #{result}"
      end
    end
  end
end
