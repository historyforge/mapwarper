module XyzTiles
  # A zoom-30 grid fits signed 32-bit tile coordinates. Bound the input
  # before exponentiation and reject partial numbers and nested query values.
  MAX_ZOOM = 30

  def tile
    return head :bad_request unless [nil, 'png'].include?(request.path_parameters[:format])

    z, x, y = params.values_at(:z, :x, :y)
    return head :bad_request unless [z, x, y].all? { |v| v.is_a?(String) && v.match?(/\A[0-9]{1,10}\z/) }
    z, x, y = [z, x, y].map(&:to_i)
    return head :bad_request if z > MAX_ZOOM

    width = 1 << z
    return head :bad_request if x >= width || y >= width

    render_wms('BBOX' => xyz_bounds(x, y, width), 'FORMAT' => 'image/png',
               'SERVICE' => 'WMS', 'VERSION' => '1.1.1', 'REQUEST' => 'GetMap',
               'SRS' => 'EPSG:900913', 'WIDTH' => '256', 'HEIGHT' => '256')
  end

  private

  def render_cache_route
    return :wms if action_name == 'wms'

    if request.query_string.match?(/\Amonitor=[0-9]+\z/)
      return :probe
    end

    :xyz
  end

  # XYZ rows increase southward. WMS bounds run west, south, east, north.
  def xyz_bounds(x, y, width)
    half_world = Math::PI * 6_378_137
    span = 2 * half_world / width
    [x * span - half_world, half_world - (y + 1) * span,
     (x + 1) * span - half_world, half_world - y * span].join(',')
  end
end
