namespace :warper do
  desc "Repair missing bounds on rectified maps, optionally restricted to comma-separated map IDs"
  task :map_updatebbox, [:id] => :environment do |_, args|
    maps = Map.warped
    ids = args.to_a.map { |id| Integer(id, 10) }.uniq
    if ids.any?
      maps = maps.where(id: ids)
      unknown = ids - maps.ids
      raise ArgumentError, "Missing or unrectified map IDs: #{unknown.join(', ')}" if unknown.any?
    end

    incomplete = maps.where("bbox IS NULL OR bbox_geom IS NULL")
    MapBoundsMaintenance.run(incomplete, missing_only: true)
  end
end

module MapBoundsMaintenance
  def self.run(maps, missing_only:)
    action = missing_only ? "Repair missing bounds for" : "Regenerate all bounds for"
    count = maps.count
    return puts("0 rectified maps selected") if count.zero?

    puts "#{action} #{count} rectified maps? [y/N]"
    return unless STDIN.gets.to_s.strip.casecmp?("y")

    failures = []
    maps.find_each do |map|
      if map.has_changes_to_save?
        raise RasterBoundsError, "Loading this record changed #{map.changed.join(', ')}. Resolve before repairing bounds."
      end
      result = map.update_bbox(missing_only: missing_only)
      puts "Map #{map.id} (#{map.title}): #{result}"
    rescue RasterBoundsError, ActiveRecord::RecordInvalid => error
      failures << "Map #{map.id} (#{map.title}): #{error.message}"
    end
    raise failures.join("\n") if failures.any?
  end
end
