class EnforceWgs84Bounds < ActiveRecord::Migration[8.1]
  def up
    normalize_bounds(:maps, [0, 4236, 4326])
    normalize_bounds(:layers, [0, 4326])
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "Original bounds SRIDs vary by installation"
  end

  private

  def normalize_bounds(table, known_srids)
    execute "LOCK TABLE #{table} IN ACCESS EXCLUSIVE MODE"
    srid = select_value(<<~SQL)
      SELECT postgis_typmod_srid(atttypmod)
      FROM pg_attribute
      WHERE attrelid = '#{table}'::regclass AND attname = 'bbox_geom' AND NOT attisdropped
    SQL
    unless known_srids.include?(srid)
      raise "Unexpected SRID #{srid.inspect} for #{table}.bbox_geom"
    end
    return if srid == 4326

    # SRID 0 columns can hold individually tagged geometries. Only the
    # historical maps column declared as 4236 had the transposed SRID.
    unexpected = select_values(<<~SQL)
      SELECT DISTINCT ST_SRID(bbox_geom) FROM #{table}
      WHERE ST_SRID(bbox_geom) NOT IN (#{srid}, 4326)
    SQL
    raise "Unexpected SRIDs #{unexpected.inspect} in #{table}.bbox_geom" if unexpected.any?

    # MapWarper computed longitude/latitude extents from WGS 84 rasters.
    # Correct the label without reprojecting the coordinates.
    execute <<~SQL
      ALTER TABLE #{table} ALTER COLUMN bbox_geom TYPE geometry(Polygon,4326)
      USING ST_SetSRID(bbox_geom, 4326)
    SQL
  end
end
