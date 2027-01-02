# Map storage and repairs

## Source image conversion

New uploads become available after GDAL creates the source TIFF and verifies
its dimensions, bands and overview checksums. Back up the source directory
together with the database. Use each map's `filename` to locate its TIFF.
New TIFFs use unique generated names. Existing paths remain unchanged.

On conversion failure, the application records the error and the path of
the original bytes in the server log. The recovery directory defaults to
`storage/failed_uploads`. Set `MAPWARPER_FAILED_UPLOADS` to a private,
persistent directory writable by both web and import workers. Keep it
outside the web root and on storage with space independent of the TIFF
volume so a full volume still permits recovery. Review retained originals
and remove them after recovery. The application does not expire them.

## Clipping masks

Back up PostgreSQL with the original source TIFFs. Each map can have a
`draft_mask` and an `applied_mask`. Both are JSONB MultiPolygons measured
in pixels from the top left of the immutable source. The editor uses
bottom-left coordinates. The projected `mask_geojson` is for display only.

A masked rectification copies the source into a private working directory
beside the destination, burns 17 into the first three bands outside the
applied polygon, and uses that RGB value as source nodata. Allow space for
one working source copy plus the new output and overviews per concurrent
rectification. The temporary files are removed on success and exceptions.
Rendering reads the existing rectified TIFF.

### Upgrading a file-backed installation

The schema migration adds storage only. Preserve the old volume, including
GML pairs, masked TIFFs and published outputs. Import drafts and applied
geometry separately during the rebuild. Check regenerated pixels against
the stored copies before retiring any historical files. A later draft may
differ from what was applied. Existing rectified imagery remains readable.
Editing or using an unimported applied mask fails explicitly.

Before switching traffic, check for outstanding imports and files that
would shadow the Rails editor endpoint. Run these checks against the new
deployment after mounting storage and migrating the database.

```sh
bin/rails runner 'p Map.where(mask_status: [1, 2], applied_mask: nil).pluck(:id)'
find -L public/mapimages -name '*.gml.ol' -print
```

Review every returned ID and reconcile historical draft files, including
those on unmasked maps. Keep archived GML outside the public tree. Route
`/mapimages/:id.gml.ol` to Rails through the front-end server and verify
that a saved draft reloads before opening the editor to users.

## Repairing mosaic indexes

Use GDAL with `ogrinfo -json -features` support (tested on 3.10.3). After a
restore or a change of raster paths, pause edits and run
`bundle exec rake warper:repair_mosaic_indexes` in the target environment.
The task checks all mosaics, including hidden ones. Review the names and
reasons and answer `y` to repair or `n` to audit only. To restrict the scan,
use `bundle exec rake 'warper:repair_mosaic_indexes[12,34]'`.

Missing rectified TIFFs require investigation. The task reports failures
with a nonzero exit and retains successful repairs. Repeat the full audit
until it exits successfully with zero candidates. Mosaics without rectified
sheets have no index or spatial bounds and return HTTP 204 for WMS and XYZ.
