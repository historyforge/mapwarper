# MapWarper bug ledger

The Rails upgrade expanded the [test suite](test) to cover the full workflow
from uploading a scan and placing control points to publishing a map and
rendering a mosaic. Browser tests exercise the editor, and integration tests
check the resulting imagery with PostGIS, GDAL and MapServer.

## Serving, exports and browser behavior

| Defect | Correction and verification | Commit |
|---|---|---|
| Mosaic outlines stopped at the first 50 sheets | Render all visible rectified sheet IDs, titles and bounds in one query, independent of the paginated list. Chromium checks 101 outlines, exact membership, repeated toggling and the last popup. Invalid bounds identify the sheet and prevent a partial overlay. Request tests cover visitor and editor access. | `4097b9a` |
| Basemap search sent browsers to `/maps/missing.png` | Resolve thumbnail URLs through the asset helper. Request tests follow links from a map page and compare the returned PNG bytes for a map without an upload, an empty mosaic and a private first sheet. Uploaded URLs are preserved. | `1cd4a03` |
| Missing map and mosaic targets produced secondary format errors | Return empty 404s for missing WMS targets, XYZ tiles, KML and control point CSV. Request tests cover both controllers, including extensionless tiles, and preserve page redirects and JSON errors. | `1cd4a03` |
| Anonymous mosaic comments raised 30,314 template errors | Use the Devise user sign-in route. Request tests follow the visitor link and check the signed-in form. | `aac949a` |
| JOSM templates were navigable before substitution | Show copyable text for maps and mosaics. Verified substituted EPSG:4326 and EPSG:3857 requests and retained working capabilities links. | `164a272` |
| Malformed KML `DBOX` requests raised 500s or generated broken WMS links | Both map and mosaic exports return an empty 400 for invalid coordinates, extents or draw orders. Subdivision stops before draw order overflow or a zero-area child. Request tests cover malformed inputs and follow valid overlays to rendered pixels. | `53974a8` |
| KML produced invalid or unusable regional overlays | Share the builder, preserve HTTPS and localized URLs, and correct regional loading. Validated 48 sampled documents against the schema. Chrome followed imagery links and checked pixels. Google Earth itself was not tested. | `f60aabc` |
| Empty mosaics raised 517 KML exceptions | Return 404 for KML without rectified imagery. Covered both map and mosaic routes. | `93f3697` |
| Export popups linked literal XYZ templates and the application advertised unavailable imagery | Offer copyable templates only for eligible imagery. Check export tabs, popups, search and API output. Preserve source previews. Chrome verified copy and paste. | `93f3697` |
| Invalid tile coordinates silently became tile zero | Validate path and query coordinates, zoom 0–30 and tile ranges before rendering. Reject invalid XYZ with 400. Valid requests without rectified imagery return 204. | `93f3697` |
| File cache served stale map and mosaic renders | Verify changed pixels after same-second rewarping and sheet removal. Refresh the file cache and require client revalidation. | `0c17ff6`, `05c5fe6` |
| Recent rectifications included the wrong map states and news used an incorrect expiry duration | Select public warped and published maps and use a one-day cache duration. Browsing tests cover the map selection. | `05c5fe6` |
| Map type changes lost the confirmation and warped previews used the wrong mosaic ID | Return the confirmation to the form and address the associated mosaic. Covered by browsing tests. | `05c5fe6` |
| WMS legend requests called `thumb` before loading the mosaic | Load the mosaic before dispatching GetLegendGraphic. Request tests cover empty and populated mosaics. | `c25765f`, `168f8c8` |
| Empty and private mosaic thumbnails used incorrect asset URLs | Resolve placeholder asset paths and check public, private and empty redirects. This is separate from the single nil receiver above. | `05c5fe6` |
| Toolbars could retain a different page language | Load translations per page in all layouts. Chrome switched English → Dutch → Japanese → Catalan → English and checked both control-point toolbars. | `d38ba73` |

## Spatial integrity, uploads and processing

| Defect | Correction and verification | Commit |
|---|---|---|
| Mixed SRIDs caused 1,413 PostGIS errors | Correct the historical 4236 label to 4326 without transforming coordinates. Constrain both geometry columns and share search logic. Migration and geographic search tests cover legacy input. | `bbcc108` |
| Bounds maintenance could leave a text extent without a polygon | Verify TIFF extents, preserve matching values and report discrepancies. A local repeat repair found zero remaining candidates. | `f1359ff` |
| Deleting maps left stale references, including hidden mosaics | Refresh every affected index, bounds, counts and cached imagery. Test shared-map deletion and overlapping merges. | `098fe57` |
| Removing the last rectified sheet or clearing a selection left stale imagery | Distinguish an omitted selection from an explicit empty selection. Clear derived state even when unrectified members remain. Test web removal, empty WMS and XYZ. | `098fe57` |
| Index creation could misreport success or publish invalid output | Verify staged GDAL output before replacing an index. Exercise missing rasters and reconciliation with real shapefiles. | `098fe57` |
| Failed conversion could mark an upload available and lose the original | Verify source TIFF and overviews, reject failed downloads, retain failed uploads privately and defer deletion until commit. Request tests preserve metadata-only creation as unloaded. | `1ddae35` |
| Binary JPEG comments could break raster inspection | Read structured band information. Import tests cover non-UTF-8 metadata. | `05c5fe6` |
| Failed masks could appear successful | Report crop failure and preserve existing output. Verify interior and exterior pixels with GDAL. | `c56ad60` |
| The display mask used GDAL’s automatic fit even when the raster used an explicit transform. | Pass the same transform to `ogr2ogr` and `gdalwarp` during masked rectification. Tests check projected vertices and TIFF transparency for affine and thin-plate spline fits. Standalone previews use automatic fitting. Existing display polygons require separate review. | `aca5ef3` |
| A valid pixel crop could project to an invalid outline even when GDAL returned every feature. Quadratic transforms could produce self-intersections or collapse a ring. | Validate the entire projected MultiPolygon in EPSG:3857 with PostGIS before saving a crop or building a TIFF. Combined web and API requests use the selected transform for the preview when enough points exist. Regression tests cover overlapping parts, a folded ring, a valid affine alternative and preservation of the last good outline and TIFF. Historical repairs remain separate. | `4dee0f6` |
| Web and API rectification accepted too few points for higher polynomial orders | Validate the exact hard points passed to GDAL. Require 3 for automatic, first-order and thin plate spline, 6 for second-order and 10 for third-order. Report the shortfall in the UI and API (422). A completed mask remains saved when the warp is rejected. | `7ead057` |
| Failed rewarping could damage published imagery | Preserve the prior TIFF, bounds, timestamp and publication state. Tested with collinear control points. | `b8fa884` |
| Rectification could publish unreadable reduced-resolution imagery | Verify overview reads before publication. Rebuilt both affected files locally and checked all six levels and identical full-resolution pixels. | `81c147c` |
| Batch imports lost depicted years or failed on a fresh checkout | Correct the CSV field and provide the import log directory. Test persisted metadata and raster creation. | `595730f` |
| Background imports concealed rejected rows | Surface missing scans and validation failures while preserving completed counts. Tested the real worker through the API. | `b6501d1` |

## Lists, accounts and upgrade compatibility

| Defect | Correction and verification | Commit |
|---|---|---|
| Rejected sign-in tokens left visitors on a generic 422 page | Offer a fresh form in all four languages. Request tests check the 303, signed-out state, Dutch alert and unchanged rejection of invalid sign-out and XML sign-in requests. Chromium submits a stale form across two sessions and signs in again to reach the upload page. | `72b6f91` |
| 51 invalid SQL ordering errors and 49 nil sort failures | Validate list keys and direction before SQL. Tests reject numeric positions, unknown columns, arrays and invalid directions. | `168f8c8` |
| Mosaic search failed when sorting by percent rectified | Compose search and percentage ordering on one relation. Test a matching named mosaic. | `168f8c8` |
| Ascending API lists could omit the sort column | Retain default keys for layers, control points, users and activity. Request tests check layer order and GCP success. | `168f8c8` |
| Group headers ignored sort choices and the footer paginated the wrong collection | Order by validated group columns or creator login, preserve newest-first default and paginate groups. Test populated lists and both creator directions. | `f888287` |
| Disk usage was missing from permitted sorts and membership timestamps were ambiguous | Include disk usage and qualify user columns. Verify both orderings against saved records. | `f888287` |
| Six account forms called a removed Devise helper | Use the Devise 5 error partial. Test invalid and valid registration, confirmation, recovery and account settings. | `890f3cb` |
| OAuth callback could reach Rails without an identity on the first request | Initialize the OmniAuth prefix before lazy route loading. Verified the first request with a simulated GitHub identity. | `0c788ec` |
| Legacy map status rendering and GDAL projection syntax failed on the upgrade path | Use plain responses and the supported EPSG identifier. Restored the request and GDAL test baseline. | `3eabef1` |
| Rails upgrade broke record updates, spatial ordering and loading historical audits | Replace removed update methods, quote spatial ordering and permit the specific historical audit types. Read legacy audit fixtures without rewriting records. | `37c9d8f`, `2eef3fd` |
| Token authentication needed to preserve API clients across the upgrade | Retain user ID and token headers and accept numeric JSON IDs. Test valid and invalid credentials and role checks. | `9abfebe`, `cec7a19` |
| Test fixtures could claim a warp without a raster and leak crop artifacts | Use real raster fixtures where an index requires them and isolate crop files. These were test defects. | `3eabef1`, `b7a25df` |

Related feature work in `dc0a805` adds independent signup, groups and comments switches. Existing installations default to enabled. Disabling features is optional and does not repair historical data.

## Docker Compose and test infrastructure

| Defect | Correction and verification | Commit |
|---|---|---|
| A Dutch request left the thread in Dutch, changing later rectification errors and a forked import worker’s validation log | Scope the locale to the request with `I18n.with_locale`. A regression test rendered a Dutch page from a Japanese caller and verified that the caller returned to Japanese. It failed before the fix. | `e1200c0` |
| The non-root Rails process could not create `/app/db/imports` to store CSV attachments | Provision the directory with application ownership. Compose persists CSV metadata and import logs in separate volumes. API and background import tests passed, including missing scans and rejected rows. | `25212bb` |
| Chromium intermittently missed CSV navigation, the mosaic title and transformation controls | An external font request blocked rendering for 11 seconds on the isolated network. Restrict test browser DNS to local hosts and wait for the control-point and advanced panels to finish sliding before interacting. Replayed both failing browser seeds without increasing timeouts. | `25212bb` |

## API documentation

The Docker build excluded `README_API.md`, so `GET /api/v1` raised `Errno::ENOENT` and returned HTTP 500. Including the file in the build restored HTTP 200 in a rebuilt web container. A request test checks the rendered guide, code examples and section links.
