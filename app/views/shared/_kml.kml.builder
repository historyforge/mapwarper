# Regional KML overlays adapted from Jason Birch's wms2kml.
xml.instruct! :xml
xml.kml(xmlns: 'http://www.opengis.net/kml/2.2') do
  xml.Document do
    if params[:DBOX]
      west, south, east, north, order = params[:DBOX].split(',')
      extent = [west, south, east, north].map { |value| Float(value) }
      order = Integer(order, 10)
      kml_region(xml, extent)

      xml.GroundOverlay do
        xml.TimeStamp { xml.when(year) } if year.present?
        xml.drawOrder(order)
        xml.Icon do
          query = { service: 'WMS', version: '1.1.1', request: 'GetMap', srs: 'EPSG:4326',
                    width: 256, height: 256, format: 'image/png', transparent: true,
                    layers: 'image', styles: '', bbox: extent.join(',') }
          xml.href("#{wms_url}?#{query.to_query}")
        end
        xml.LatLonBox { kml_box(xml, *extent) }
      end

      west, south, east, north = extent
      [west, (west + east) / 2, east].each_cons(2) do |left, right|
        [south, (south + north) / 2, north].each_cons(2) do |bottom, top|
          kml_network_link(xml, resource, [left, bottom, right, top], order + 1)
        end
      end
    else
      xml.name(title)
      xml.Style do
        xml.ListStyle { xml.listItemType('checkHideChildren') }
      end
      kml_network_link(xml, resource, bounds.split(','), 1, year: year)
    end
  end
end
