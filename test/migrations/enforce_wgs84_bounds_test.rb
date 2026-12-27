require 'test_helper'
require Rails.root.join('db/migrate/20261226230000_enforce_wgs84_bounds')

class EnforceWgs84BoundsTest < ActiveSupport::TestCase
  setup do
    @db = ActiveRecord::Base.lease_connection
  end

  test "corrects the historical map typo and retains WGS 84 mosaic coordinates" do
    migrate_bounds(4236, 4326)
  end

  test "upgrades the unlabelled schema used by later installations" do
    migrate_bounds(0, 0)
  end

  test "rejects other projections even in a column with no fixed SRID" do
    create_bounds(:maps, 0)
    @db.execute("UPDATE maps SET bbox_geom = ST_MakeEnvelope(0, 0, 100, 100, 3857)")
    error = assert_raises(RuntimeError) { EnforceWgs84Bounds.new.up }
    assert_match(/3857.*maps/, error.message)
  end

  private

  # Temporary tables shadow the application tables for this transaction.
  def create_bounds(table, srid)
    @db.execute <<~SQL
      CREATE TEMP TABLE #{table} (bbox_geom geometry(Polygon, #{srid})) ON COMMIT DROP
    SQL
    @db.execute <<~SQL
      INSERT INTO #{table} VALUES (ST_MakeEnvelope(-77, 42, -76, 43, #{srid})), (NULL)
    SQL
  end

  def migrate_bounds(map_srid, layer_srid)
    create_bounds(:maps, map_srid)
    create_bounds(:layers, layer_srid)
    EnforceWgs84Bounds.new.up

    %w[maps layers].each do |table|
      assert_equal 4326, @db.select_value(<<~SQL)
        SELECT postgis_typmod_srid(atttypmod) FROM pg_attribute
        WHERE attrelid = '#{table}'::regclass AND attname = 'bbox_geom'
      SQL
      assert_equal 1, @db.select_value("SELECT count(*) FROM #{table} WHERE bbox_geom IS NULL")
      assert_equal 1, @db.select_value(<<~SQL)
        SELECT count(*) FROM #{table}
        WHERE ST_Equals(bbox_geom, ST_MakeEnvelope(-77, 42, -76, 43, 4326))
      SQL
    end
  end
end
