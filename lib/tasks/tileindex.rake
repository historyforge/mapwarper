namespace :warper do
    desc "makes tileindex for all visible layers and gets the bounds for the layer. affects ALL layers. p"
    task(:layer_updatetileindex => :environment) do
    puts "(Re)creating tileindex for all layers"
    puts "only affects visible layers, i.e. those where is_visible => true"
    puts "and only layers which have rectified maps within them"
    puts "also updates the counts for the maps"
    puts "This may slow down the server"
    puts "Are you sure you want to continure? [y/N]"
    break unless STDIN.gets.match(/^y$/i)
    puts
    count = 0
    layers = Layer.visible.all
    layers.each do |layer|
      layer.update_counts
      if layer.rectified_maps_count > 0
        layer.update_layer
        #sleep(0.2)
        #print '.'
        puts " #{layer.id}"
        $stdout.flush
        count += 1
      end
        sleep(0.2)
      end 
    puts "\n Count = #{count} layers done"
    end
end

namespace :warper do
  desc "Audit mosaic indexes and confirm repairs, optionally restricted to comma-separated mosaic IDs"
  task :repair_mosaic_indexes, [:id] => :environment do |_, args|
    ids = args.to_a.map { |id| Integer(id, 10) }.uniq
    layers = ids.empty? ? Layer.all : Layer.where(id: ids)
    if ids.any?
      unknown = ids - layers.ids
      raise ArgumentError, "Unknown mosaic IDs: #{unknown.join(', ')}" if unknown.any?
    end

    candidates = []
    failures = []
    layers.find_each do |layer|
      reason = MosaicAudit.problem(layer)
      next unless reason

      puts "Mosaic #{layer.id} (#{layer.name}): #{reason}"
      candidates << layer.id
    rescue MosaicIndex::Error => error
      failures << "Mosaic #{layer.id} (#{layer.name}): #{error.message}"
    end

    puts "#{candidates.size} mosaics selected for repair"
    if candidates.any?
      puts "Repair these mosaics? [y/N]"
      if STDIN.gets.to_s.strip.casecmp?("y")
        Layer.where(id: candidates).find_each do |layer|
          layer.with_lock do
            next unless MosaicAudit.problem(layer)

            layer.update_layer
            remaining = MosaicAudit.problem(layer.reload)
            raise MosaicIndex::Error, remaining if remaining
            puts "Repaired mosaic #{layer.id} (#{layer.name})"
          end
        rescue MosaicIndex::Error, ActiveRecord::RecordInvalid => error
          failures << "Mosaic #{layer.id} (#{layer.name}): #{error.message}"
        end
      end
    end
    raise failures.join("\n") if failures.any?
  end
end

module MosaicAudit
  def self.problem(layer)
    paths = layer.rectified_paths
    index = MosaicIndex.new(layer.tileindex_path)
    if paths.empty?
      return "clear obsolete index or bounds" if index.present? || layer.bbox || layer.bbox_geom
    else
      return "missing or incomplete index" unless index.complete?

      entries, extent = index.read
      return "index paths differ from rectified membership" unless entries.sort == paths.sort
      return "missing or inconsistent bounds" unless bounds_match?(layer, extent)
    end
    return "incorrect counts" unless layer.maps_count == layer.maps.real_maps.count &&
                                     layer.rectified_maps_count == paths.size
  end

  def self.bounds_match?(layer, extent)
    return false unless layer.bbox && layer.bbox_geom

    values = layer.bbox.split(',', -1).map { |n| Float(n, exception: false) }
    # Historical ogrinfo output rounded the envelope to six decimal places.
    return false unless values.size == 4 && values.zip(extent).all? { |a, b| a && (a - b).abs <= 5.1e-7 }

    Layer.where(id: layer.id).where("ST_Equals(bbox_geom, ST_MakeEnvelope(?, ?, ?, ?, 4326))", *values).exists?
  end
end
