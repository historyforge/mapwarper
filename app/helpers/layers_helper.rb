module LayersHelper
  def mosaic_outlines(maps)
    # A single query keeps the overlay independent of table pagination.
    sheets = maps.warped.distinct.order(:id).pluck(:id, :title, :bbox)
    outlines = sheets.map do |id, title, bbox|
      bounds = bbox.to_s.split(',', -1).map { |value| Float(value, exception: false) }
      unless bounds.all? && valid_geographic_bounds?(bounds)
        Rails.logger.error("Invalid mosaic outline bounds for map #{id}: #{bbox.inspect}")
        return { invalid_map_id: id }
      end
      { id: id, title: title, bounds: bounds }
    end
    { sheets: outlines }
  end
end
