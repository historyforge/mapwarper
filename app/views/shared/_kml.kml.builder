# Regional KML overlays adapted from Jason Birch's wms2kml.
xml.instruct! :xml
xml.kml(xmlns: 'http://www.opengis.net/kml/2.2') do
  xml.Document do
    if @kml_region
      extent = @kml_region.extent
      kml_region(xml, extent)

      xml.GroundOverlay do
        xml.TimeStamp { xml.when(year) } if year.present?
        xml.drawOrder(@kml_region.order)
        xml.Icon do
          query = { service: 'WMS', version: '1.1.1', request: 'GetMap', srs: 'EPSG:4326',
                    width: 256, height: 256, format: 'image/png', transparent: true,
                    layers: 'image', styles: '', bbox: extent.join(',') }
          xml.href("#{wms_url}?#{query.to_query}")
        end
        xml.LatLonBox { kml_box(xml, *extent) }
      end

      @kml_region.each_child do |bounds, order|
        kml_network_link(xml, resource, bounds, order)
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
