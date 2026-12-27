module KmlHelper
  def kml_box(xml, west, south, east, north)
    xml.north(north)
    xml.south(south)
    xml.east(east)
    xml.west(west)
  end

  def kml_region(xml, bounds)
    xml.Region do
      xml.LatLonAltBox { kml_box(xml, *bounds) }
      xml.Lod do
        xml.minLodPixels(128)
        xml.maxLodPixels(-1)
      end
    end
  end

  def kml_network_link(xml, resource, bounds, order, year: nil)
    xml.NetworkLink do
      xml.TimeStamp { xml.when(year) } if year.present?
      kml_region(xml, bounds)
      xml.Link do
        xml.href(polymorphic_url(resource, format: :kml, locale: nil, DBOX: (bounds + [order]).join(',')))
        xml.viewRefreshMode('onRegion')
      end
    end
  end
end
