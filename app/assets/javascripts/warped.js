var warpedmap;
var previewTiles;
var maxOpacity = 1;
var minOpacity = 0.1;


function warpedinit() {
    OpenLayers.IMAGE_RELOAD_ATTEMPTS = 3;
    OpenLayers.Util.onImageLoadErrorColor = "transparent";
    var options_warped = {
        projection: new OpenLayers.Projection("EPSG:900913"),
        displayProjection: new OpenLayers.Projection("EPSG:4326"),
        units: "m",
        numZoomLevels: 20,
        maxResolution: 156543.0339,
        maxExtent: new OpenLayers.Bounds(-20037508, -20037508,
            20037508, 20037508.34),
        controls: [
            new OpenLayers.Control.Attribution(),
            new OpenLayers.Control.LayerSwitcher(),
            new OpenLayers.Control.Navigation(),
            new OpenLayers.Control.PanZoomBar()
        ]
    };

    warpedmap = new OpenLayers.Map('warpedmap', options_warped);
    // create OSM layer
    mapnik3 = mapnik.clone();
    warpedmap.addLayer(mapnik3);

    addMosaicOverlays(warpedmap, warpedImagery.mosaics, I18n['warped']['warped_layer']);
    previewTiles = imageryTiles(I18n['warped']['warped_map'], warpedImagery.tiles);
    var opacity = .7;
    previewTiles.setOpacity(opacity);
    warpedmap.addLayer(previewTiles);

    clipmap_bounds_merc = warped_bounds.transform(warpedmap.displayProjection, warpedmap.projection);

    if (mask_geojson) {
      var vector = new OpenLayers.Layer.Vector("GeoJSON", {
        projection: "EPSG:4326"
      });
      var gformat = new OpenLayers.Format.GeoJSON();
      vector.addFeatures(gformat.read(mask_geojson));
      warpedmap.zoomToExtent(vector.getDataExtent());
    } else {
      warpedmap.zoomToExtent(clipmap_bounds_merc);
    }

    //set up slider
    jQuery("#slider").slider({
        value: 100 * opacity,
        range: "min",
        slide: function(e, ui) {
            previewTiles.setOpacity(ui.value / 100);
            OpenLayers.Util.getElement('opacity').value = ui.value;
        }
    });


}

function changeOpacity(byOpacity) {
    var newOpacity = (parseFloat(OpenLayers.Util.getElement('opacity').value) + byOpacity).toFixed(1);
    newOpacity = Math.min(maxOpacity,
        Math.max(minOpacity, newOpacity));
    OpenLayers.Util.getElement('opacity').value = newOpacity;
    previewTiles.setOpacity(newOpacity);
}
