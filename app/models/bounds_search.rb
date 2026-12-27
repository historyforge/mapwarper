class BoundsSearch
  ENVELOPE = "ST_MakeEnvelope(?, ?, ?, ?, 4326)"

  def initialize(extents, operation)
    @extents = extents
    @operation = operation
  end

  def condition
    predicate = @operation == "within" ? "ST_Within" : "ST_Intersects"
    ["#{predicate}(bbox_geom, #{ENVELOPE})", *@extents]
  end

  def order
    if @operation == "intersect"
      Arel.sql("ABS(ST_Area(bbox_geom) - ST_Area(#{ENVELOPE})) ASC", *@extents)
    else
      Arel.sql("ST_Area(bbox_geom) DESC")
    end
  end
end
