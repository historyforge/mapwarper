xml << render('shared/kml', resource: @map, title: @map.title, bounds: @map.bounds,
              year: nil, wms_url: wms_map_url(@map, locale: nil))
