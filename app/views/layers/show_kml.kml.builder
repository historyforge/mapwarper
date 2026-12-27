xml << render('shared/kml', resource: @layer, title: @layer.name, bounds: @layer.get_bounds,
              year: @layer.depicts_year, wms_url: wms_layer_url(@layer, locale: nil))
