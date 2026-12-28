module RegionalKml
  # KML drawOrder is an XML Schema signed int.
  DRAW_ORDER = (-(2**31)..(2**31 - 1))
  COORDINATE = /\A[+-]?(?:\d+(?:\.\d+)?|\.\d+)(?:[eE][+-]?\d+)?\z/

  Region = Data.define(:extent, :order) do
    def each_child
      return if order == DRAW_ORDER.end

      west, south, east, north = extent
      x = (west + east) / 2
      y = (south + north) / 2
      # At floating-point resolution a midpoint may coincide with an edge.
      return unless west < x && x < east && south < y && y < north

      [west, x, east].each_cons(2) do |left, right|
        [south, y, north].each_cons(2) do |bottom, top|
          yield [left, bottom, right, top], order + 1
        end
      end
    end
  end

  private

  def render_kml
    if params.key?(:DBOX)
      @kml_region = parse_kml_region(params[:DBOX])
      return head :bad_request unless @kml_region
    end

    render action: 'show_kml', layout: false
  end

  def parse_kml_region(value)
    return unless value.is_a?(String)

    fields = value.split(',', 6)
    return unless fields.size == 5

    raw_order = fields.pop
    return unless raw_order.match?(/\A[+-]?\d+\z/)

    order = raw_order.to_i
    return unless DRAW_ORDER.cover?(order)
    return unless fields.all? { |field| COORDINATE.match?(field) }

    extent = fields.map { |field| Float(field, exception: false) }
    return unless extent.all? && valid_geographic_bounds?(extent)

    Region.new(extent, order)
  end
end
