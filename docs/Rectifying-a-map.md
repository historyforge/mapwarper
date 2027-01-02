# Rectify and publish a historical map

Pick a sheet with landmarks you can still identify today. For a city atlas,
try four street intersections near different corners. Keep a fifth landmark
in reserve so you can check the result independently.

![MapWarper editor](../app/assets/images/Screenshot_MapWarper.png)

1. **Upload the scan.** Sign in with permission to edit, give the map a recognizable title and wait for conversion. Locate the neighborhood on the reference map.
2. **Pair landmarks.** In the rectification editor choose Add Control Point. Click the same intersection on the scan and reference map and save the pair. Repeat across the sheet. Reopen the editor to check the points were saved.
3. **Clip if necessary.** Trace the usable area inside the printed border, close the polygon and apply the mask. Reopen the clipping editor and check the outline. Use the mask when rectifying. A saved draft can differ from the applied mask.
4. **Rectify.** Start with the automatic transformation. Compare the unused landmark and inspect the edges. If one corner stretches, check for a misplaced pair and add nearby landmarks before trying a more complex transformation.
5. **Publish when ready.** Check permission to share the scan. Choose Publish, then open Export. Download the rectified GeoTIFF for GIS work or copy the advertised XYZ template or WMS endpoint for a viewer.
6. **Join sheets.** Create a mosaic, name it and select the rectified sheets. Inspect a seam where two sheets meet. Check visibility and use the mosaic's own WMS endpoint to see the combined result.

For a public map, open a fresh signed-out session and load a tile inside
the sheet. Check that the image actually shows the right place. For a
mosaic, check both sides of the seam at two zoom levels. A capabilities
document alone cannot tell you whether the server can open the TIFFs.
