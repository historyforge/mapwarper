# MapWarper bug ledger

Review through `53974a8` on local `master`, December 28, 2026. The evidence comes from the HFMaps Puma log recovered for September 7 through December 26, the subsequent database and file inspection, and local upgrade tests. Counts describe historical occurrences. One request can produce multiple lines. The tables below break down related categories and should not be added together.

**Deployment status.** The two operational fixes below were applied on HFMaps. Application fixes were tested locally. Production data repairs are deferred until the replacement server. The historical log cannot measure the effect of undeployed fixes.

## Still open

| Finding | Evidence and next check |
|---|---|
| Recurring independent backups | The database dump shares storage with imagery. Both scheduled runs through December 28 succeeded. Implement and restore-test off-site source TIFF and database backups, including the original PNG and TIFF for orphaned upload 2537. A manual snapshot alone gives no recurring coverage. |

## Log reconciliation

The **93,485 MapServer exceptions** consist of 68,790 unsupported SRS values, 24,595 drawing failures and the 100 other WMS errors below. The 68,790 consist of 67,675 literal `{proj}` values, 1,111 truncated `EPSG` values and four empty values. No legitimate unsupported projection was identified.

| Drawing failure | Count | Disposition |
|---|---:|---|
| Maps still unrectified at inspection | 16,381 | 16,375 literal XYZ templates, one incomplete tile URL and five direct WMS requests. See `93f3697`. |
| Maps absent at inspection | 2,102 | 2,101 stale mosaic reads after deletion and one literal XYZ template before deletion. See below. |
| Rectified files present at later inspection | 1,288 | 802 before first rectification and 486 after failed re-rectification. See below. |
| Missing Elmira sheet 593 | 1,018 | Regenerate on the replacement host. |
| Missing source TIFFs | 1,685 | Three filenames account for all errors. Four records need review. |
| Missing mosaic shapefiles reported while drawing | 1,196 | Another 459 standalone IO errors bring the shapefile total to 1,655. |
| GDAL raster reads | 925 | Damaged overviews on maps 534 and 1606. Local repair verified. |
| **Total** | **24,595** | |

### The single nil thumbnail receiver

On October 8 at 13:38:35 Eastern, worker 29009 returned HTTP 500 for `GET /layers/wms/30?SERVICE=WMS&VERSION=1.1.1&SLD_VERSION=1.1.0&REQUEST=GetLegendGraphic&FORMAT=image%2Fpng&LAYER=image&STYLE=&TRANSPARENT=true`. This was **Sanborn Fire Insurance Maps 1898** (30), used by Tompkins as the **1898 Sanborn Fire Insurance Atlas of Ithaca**. Nearby capabilities and map requests succeeded.

The original trace points to `LayersController#thumb` at line 26, called from `#wms` at line 492. On HFMaps (`8bb8d2f`), the legend branch calls `thumb` before line 499 loads the layer. Direct Ruby calls do not run the action's `find_layer` callback. The receiver of `@layer.thumb` was nil. The first public sheet (146) had an 83×100 PNG thumbnail at inspection.

Commit `c25765f` already moved the lookup before dispatch. A temporary local request test on `089b70d` replayed the exact URL and its `/mosaics/wms/30` equivalent with an uploaded fixture. Both redirects led to HTTP 200 PNGs matching the generated thumbnail byte for byte (11 assertions). This verifies local behavior. HFMaps still runs the old code.

### The four failed CSRF checks

All four were HTML POSTs to `/u/sign_in` on September 19 between 06:36:47 and 06:37:21. The same client submitted the same email and token four times with no intervening form load. Each returned 422. After another visit to `/maps/new`, a fresh sign-in form passed the CSRF check. The client requested confirmation instructions, followed a confirmation link, signed in and reached the upload page at 06:40:44. This looks like one legitimate visitor. The logs cannot establish why the original token failed.

A local integration probe on `56be262` with forgery protection enabled reproduced two blank-email submissions followed by normal unconfirmed-account handling. Submitting a form from a previous session twice produced two 422s and left the visitor signed out. A fresh form allowed sign-in and return to `/maps/new`. The generic rejection page offered no way to retry. The HTML sign-in handler now rejects the submission and issues a 303 to a fresh sign-in form with a localized alert. It never replays credentials. A successful retry uses the destination stored in the current session.

### The 76 unknown format errors

All returned HTTP 406. About 75 look automated. One address requested 41 paths ending in `.map`, 24 home page errors coincided with probes of unrelated software or configuration files from the same clients, and ten occurred during archive and database dump scans. Concurrent log lines make individual probe paths uncertain.

The remaining request was an HTML GET for `/layers/302/maps` (Schenectady Sanborn-1965). The client also requested Schenectady City 1940 EDs and WMS URLs for both mosaics. Its identity is uncertain. The internal endpoint serves JSON and XML. All 1,852 other observed requests to the mosaic maps endpoint specified JSON. Local requests confirmed that JSON, XML and the documented `/api/v1/layers/:id/maps` work. No broken HTML link was established.

**Separate viewer defect before the fix.** On `37833df`, a local Chromium probe of a 276-sheet test mosaic captured one successful `/layers/:id/maps?format=json` request. The response advertised six pages. Turning on map outlines showed only 50 features. The same test showed 50 of 51 at the page boundary. The viewer loaded only the first page. The inventory lists nine active mosaics with more than 50 warped sheets. This affects the MapWarper outline overlay, independently of WMS tile rendering.

### The 754 missing record errors

All 754 requests matched routes and ended in HTTP 406. Only seven could be matched to retained Nginx requests, all without referrers. Client attribution is approximate.

| Requests | Evidence |
|---:|---|
| 490 | Four bursts of 256-pixel WMS GetMap requests from two addresses on September 13 and 16. The bounding boxes and nearby successful requests suggest real overlay use. |
| 240 | KML downloads from 239 addresses, consistent with automated revisits. Audits confirm deletion before access for Walnut Hills maps 2604 (48), 2610 (44), 2609 (43), 2597 (30) and 2606 (29). Another 46 targeted missing mosaic 359. |
| 11 | Every `/maps/missing.png` request followed `/search.json` from the same address in the same or next second. |
| 9 | Likely crawler probes for `/maps/sitemap.xml` and `/maps/sitemap_index.xml`. |
| 4 | GetCapabilities for map 2604, WMS for deleted map 1764, control point CSV for map 2597 and `/maps/1.0`. |

**Historical overlay URLs.** New Orleans accounted for 256 requests to mosaic 215 alongside map 2501 (Sanborn 1895, Duncan Plaza). Walnut Hills accounted for 108 to mosaic 2624, 42 to 2609 and 84 to 369. The same client successfully requested *map* 2609 (Test Styles and YEAR). Mosaic 369 (Erie Canal 1917) was created on October 28, six weeks later. None of the four mosaic URLs appeared in the nine-site Forge inventory. No active Forge overlay pointed at a missing target. There is no evidence for redirecting old IDs.

**Local reproduction before the fixes.** Search for an empty mosaic returned `missing.png` in the JSON thumbnail field. The picker inserts it directly into an image tag, so a page at `/maps/123` resolves it as a map lookup. The private placeholder had the same relative path problem. With detailed exception pages disabled, missing WMS, KML, XYZ tile and control point CSV requests raised `ActionController::UnknownFormat` while handling `ActiveRecord::RecordNotFound`. The map and mosaic handlers only negotiated HTML and JSON. These requests bypass the unmatched-route fix.

### The 58,933 routing errors

**An estimated 53,871 requests (91.4%) were automated.** This estimate includes scanners as well as crawlers. The evidence does not support an exact count of search crawlers or human visits. Each request enters the first matching category.

| Evidence | Count |
|---|---:|
| Probe-like paths for unrelated software, configuration, credentials or administrative endpoints, excluding known application paths and source labels | 43,506 |
| Other paths from an address requesting at least ten distinct unmatched paths in the same clock hour | 10,188 |
| Additional requests from Meta's network or with crawler-like user agents | 177 |
| Unclassified | 5,062 |
| **Total** | **58,933** |

The archive contains 58,458 GETs, 471 POSTs, two OPTIONS and two DELETEs. Matching on worker, method, path and a five-second window associated 51,325 errors with a request address. Of 6,393 matches to retained Nginx 404s by address, method, path and time (within two seconds), 31 carried bot or crawler user-agent strings. Across the archive 176 requests came from [Meta’s network](https://bgp.he.net/net/57.141.0.0/16). These signals overlap the categories above. The short Nginx sample cannot identify agents for the whole archive.

**Broken links and clients.** These counts describe destinations and overlap the traffic classification.

* 2,221 paths ended in one of twelve stored source labels, including 847 for Library of Congress. The inspection found 34 maps and six mosaics with nonempty sources lacking an HTTP(S) prefix. The list and detail views rendered these citations as relative links. A crawler could follow the same broken link as a human. The fix preserves the stored metadata and presents text citations as text.
* 126 requests on September 21 used `/mosaics/wms365` over about two and a half minutes. Walnut Hills' active **2000–2020 Census Tracts** overlay now uses `/mosaics/wms/365`. No alias was added for the typo.
* 28 thumbnail requests referenced eight maps that were subsequently absent at inspection. No current record was found to repair. Requests for paths such as `/mosaics/200/export` were not traced to a generated link.

**Handling misses.** `070f49f` returns ordinary 404s with a short log entry for unmatched routes outside development. It preserves development route diagnostics and does not rescue exceptions raised by application code. [Request tests](test/integration/routing_errors_test.rb) cover HTML, JSON, HEAD, OPTIONS and DELETE, log output, source text and web links. The local regular suite passed 190 tests and 1,537 assertions on the committed dependency set.

### The 100 remaining WMS request errors

No valid WMS request was identified among these 100. Only two matched retained Nginx requests, both without referrers. Attribution is approximate.

| Requests | Evidence |
|---:|---|
| 50 | Missing REQUEST, across 50 client addresses. Seven also had numeric replacements for VERSION. No confirmed first-party source. |
| 43 | Numeric REQUEST values across 43 addresses, sometimes with other numeric substitutions. Consistent with automated parameter changes. |
| 4 | Empty regional KML bounds preceded each all-zero BBOX. The URLs matched legacy MapWarper KML output with trailing `]]` from CDATA. The maps were unrectified at the time. |
| 3 | One client requested 400×400 images of single points on November 2. The same client retried all three with nonzero extents 26–29 seconds later and got HTTP 200. All three stored map extents were valid. |

The four historic KML sources were Map of the City of Auburn, New York, 1916 (743), Schdy County 1940 EDs Glenville (2603), 1940 WH Census Tracts (2612, deleted) and pic 1 (2705). The three point requests were for Cortland Sanborn 1908 Page 27 (2149), Schenectady topo 1927-174 (2521) and Schenectady Transportation Map (2356).

**Local replay on `8577ac3`.** Representative malformed requests to both WMS endpoints returned HTTP 200 with XML ServiceExceptionReport bodies. Valid capabilities and raster requests worked. The unrectified map KML request returned 404 and both valid regional KML exports led to PNGs. Direct requests to either regional KML endpoint with `DBOX=,,,,1`, `DBOX=0.0` or a draw order ending in `]]` returned 500. A syntactically complete all-zero box generated an unusable WMS link. The regional KML fix below rejects these inputs before rendering.

### The 1,111 truncated WMS requests

All came from 76 addresses in [Meta’s network](https://bgp.he.net/net/57.141.0.0/16). Of the requests, 1,107 came from `57.141.20.0/24` and four from `57.141.0.0/24`. The two matching requests retained in the shorter Nginx history both identified themselves as `meta-externalagent/1.1` and supplied no referrer. Both targeted **Schenectady Miller Atlas 1905** (374) on December 20. The Rails archive establishes network origin for the full set but does not identify the specific agent on every request.

All 874 map and 237 mosaic requests matched the deployed regional KML builders’ GetMap URL up to `srs=EPSG`. For each request, the same network had previously requested regional KML with `DBOX` for the same resource. In 357 cases that happened within ten seconds, and in 938 within an hour. The network-level pairing spans 582 maps and 108 mosaics. It does not prove an individual crawler followed a specific link.

The likely explanation is URL extraction stopping at the colon in `EPSG:4326`. The incoming requests already lacked the projection number, dimensions and bounding box. The shared KML builder in `f60aabc` encodes the colon and changes the parameter order. Check for recurrence after deployment. No additional projection support is indicated.

### The 1,655 mosaic shapefile errors

The deployed WMS handler passed an index path to MapServer even when a mosaic had no rectified sheets. The 1,196 drawing failures and 459 standalone IO errors split into two groups.

**699 drawing failures on five active Walnut Hills overlays.** Every failure preceded the first logged `gdaltindex` command for its mosaic. None appeared after that command through December 26 despite later requests. Times below are Eastern, September 2026, to the second.

| Mosaic | Errors | Last error | First index command | Current map |
|---|---:|---|---|---:|
| 1940 Census Tracts (361) | 336 | Sep 19 09:42:37 | Sep 19 14:16:44 | 2613 |
| 1950 Census Tracts (366) | 42 | Sep 21 10:56:13 | Sep 21 10:57:26 | 2615 |
| 1960 Census Enumeration Map (358) | 108 | Sep 13 14:03:05 | Sep 13 14:03:23 | 2619 |
| 1980 Census Tracts (363) | 84 | Sep 21 11:01:27 | Sep 21 11:01:53 | 2620 |
| 1990 Census Tracts (364) | 129 | Sep 21 10:59:59 | Sep 21 11:00:28 | 2621 |

All five have `is_visible = true`. The earlier inspection's false value was for `bbox IS NULL`. Each index had one feature pointing to the expected rectified TIFF. The shapefile extents, database bounds and GDAL raster extents agreed to six decimal places. The first 1960 index referenced map 2604. Its current sheet, 2619, was added September 21. The active 1990 mosaic (364) is distinct from **1990 Census Tracts for WH** (356), the inactive Forge overlay with stale references.

**956 failures on three mosaics without rectified sheets.** Schenectady County Beers 1866 Schenectady (254) accounted for 392, Ithaca Sanborn Atlas 1919–1920 (75) for 360 and pic 1–3 拼接地图 (370) for 204. These are the same three mosaics that raised the 517 KML exceptions. No index build was logged for any of them. Together they account for the remaining 497 drawing failures and all 459 standalone IO errors.

A temporary local integration check on master verified HTTP 204 for GetCapabilities and GetMap before membership, HTTP 400 for literal XYZ placeholders, then valid capabilities and WMS and XYZ pixels after adding and indexing a warped sheet. See `098fe57` and `93f3697`. No additional repair is indicated for these eight mosaics. Keep the migration-wide index audit.

### The 2,102 drawing failures involving deleted maps

**2,101 failures followed deletion of 12 sheets.** The remaining failure preceded deletion. The review compared the missing destination TIFF IDs with Map destruction audits, converting UTC to Eastern time. The September DELETE requests in the Rails log independently confirm the four-hour offset. Counts below are grouped by missing file. Each error had a matching request on the same worker within five seconds. One request for sheet 402 could match either Auburn mosaic, so the table groups them together.

| Missing sheets | Failures | Evidence |
|---|---:|---|
| Auburn Sanborn 1904 (402, 403, 441, 457, 459, 470, 477) | 637 | Deleted in February 2021. Both **Auburn Sanborns 1904** (52) and **Auburn Sanborn Atlas 1904** (59) still referenced deleted sheets. |
| Ithaca 1910 (365, 379) | 270 | Deleted in October 2023. Both paths remained in **Manual Example** (77). |
| 1990 Census Tracts for WH (2597) | 869 | Deleted September 20, 2026. The old **1990 Census Tracts for WH** (356) still points to this TIFF. The active 1990 overlay uses mosaic 364. |
| Test Styles and YEAR (2609) | 309 | Indexed in **TestCensusTracts** (359) September 16. Sheet deleted September 19. Errors ended three seconds before the September 21 request to delete the mosaic. |
| Test 1949 WH Tracts (2610) | 16 | Deleted September 19 at 10:18:29 Eastern. **1930 Census Tracts** (360) still referenced it at 10:19:09–10:19:10. The index was rebuilt with sheet 2614 at 14:20:04. |
| 1940 WH Census Tracts (2612) | 1 | At 01:42:08 on September 19 a client requested the literal `/maps/tile/2612/z/x/y` template. The sheet was unrectified and was deleted at 10:20:26. Covered by `93f3697`. |

The previous deletion callback looked up visible mosaics after removing their membership rows. Commit `098fe57` captures all affected IDs before destruction and refreshes their indexes. The four still-stale mosaics account for 1,776 failures. Run the existing index audit and repair on the replacement host. The other two mosaics account for 325 failures and no longer reference these sheets. Local rendering and index task tests at `dcf7ad5` passed (22 tests, 850 assertions, seed 56577), including shared-sheet deletion, cached imagery, empty mosaics and stale index repair.

### The 1,288 errors for files that existed at inspection

Comparing the log timestamps for each map with its GDAL commands and audited status transitions separates two cases.

* **802 errors across 24 maps** preceded their first recorded rectification. The files were created later. The unrectified imagery changes in `93f3697` cover this case.
* **486 errors on Schdy County 1930 EDs Rotterdam (2557)** occurred on September 12 between 12:15:13 and 12:15:59 Eastern. The deployed code deleted the prior TIFF before running GDAL. Two third-order attempts with five control points failed. The first attempt changed the map from warped to available. A second-order attempt with six points started at 12:17:48 and restored warped status at 12:18:10. The error timestamps measure requests, not the exact duration of file absence.

On master, `b8fa884` stages the replacement on the destination filesystem and renames it over the live TIFF only after successful processing. `81c147c` adds overview verification. This protects the file path during re-rectification. It does not make the file, database and mosaic index one atomic unit.

[Request regressions](test/integration/rectification_points_test.rb) cover the five-point Rotterdam failure, an existing TIFF, soft points, all five methods at and below their minimum, and combined crop and rectification. [Chrome](test/system/publish_georeferenced_map_test.rb) checks the third-order shortfall with four points and a successful switch to automatic. [Model tests](test/models/map_test.rb) verify that an insufficient count stops the warp before launching GDAL. Sufficient but geometrically unsuitable points still follow the GDAL failure path.

Two temporary local probes used a synthetic raster and real GDAL and MapServer. The five-point failures preserved the previous file byte for byte and map WMS, mosaic WMS and XYZ served its pixels. A six-point second-order replacement succeeded. A separate successful warp returned the old pixels at three processing checkpoints and new pixels after replacement. These probes did not load-test concurrent writers.

## Application fixes

### Serving, exports and browser behavior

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

### Spatial integrity, uploads and processing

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
| The display mask used GDAL’s automatic fit even when the raster used an explicit transform. On Elmira 593 this displaced one corner by about 78 m on the ground. | Pass the same transform to `ogr2ogr` and `gdalwarp` during masked rectification. Tests check projected vertices and TIFF transparency for affine and thin-plate spline fits. Standalone previews use automatic fitting. Existing display polygons require separate review. | `aca5ef3` |
| A valid pixel crop could project to an invalid outline even when GDAL returned every feature. A local quadratic replay of seven selected rehearsal maps reproduced self-intersections on 511, 636, 1713, 1727 and 1877 and a collapsed ring on 883. Map 929 passed. | Validate the entire projected MultiPolygon in EPSG:3857 with PostGIS before saving a crop or building a TIFF. Combined web and API requests use the selected transform for the preview when enough points exist. Regression tests cover overlapping parts, a folded ring, a valid affine alternative and preservation of the last good outline and TIFF. Historical repairs remain separate. | `4dee0f6` |
| Web and API rectification accepted too few points for higher polynomial orders | Validate the exact hard points passed to GDAL. Require 3 for automatic, first-order and thin plate spline, 6 for second-order and 10 for third-order. Report the shortfall in the UI and API (422). A completed mask remains saved when the warp is rejected. | `7ead057` |
| Failed rewarping could damage published imagery | Preserve the prior TIFF, bounds, timestamp and publication state. Tested with collinear control points. | `b8fa884` |
| Rectification could publish unreadable reduced-resolution imagery | Verify overview reads before publication. Rebuilt both affected files locally and checked all six levels and identical full-resolution pixels. | `81c147c` |
| Batch imports lost depicted years or failed on a fresh checkout | Correct the CSV field and provide the import log directory. Test persisted metadata and raster creation. | `595730f` |
| Background imports concealed rejected rows | Surface missing scans and validation failures while preserving completed counts. Tested the real worker through the API. | `b6501d1` |

### Lists, accounts and upgrade compatibility

| Defect | Correction and verification | Commit |
|---|---|---|
| Rejected sign-in tokens left visitors on a generic 422 page | Offer a fresh form in all four languages. Request tests check the 303, signed-out state, Dutch alert and unchanged rejection of invalid sign-out and XML sign-in requests. Chromium submits a stale form across two sessions and signs in again to reach the upload page. | `72b6f91` |
| 51 invalid SQL ordering errors and 49 nil sort failures | Validate list keys and direction before SQL. Tests reject numeric positions, unknown columns, arrays and invalid directions. | `168f8c8` |
| Mosaic search failed when sorting by percent rectified | Compose search and percentage ordering on one relation. Test a matching named mosaic. | `168f8c8` |
| Ascending API lists could omit the sort column | Retain default keys for layers, control points, users and activity. Request tests check layer order and GCP success. | `168f8c8` |
| Group headers ignored sort choices and the footer paginated the wrong collection | Order by validated group columns or creator login, preserve newest-first default and paginate groups. Test populated lists and both creator directions. | `f888287` |
| Disk usage was missing from permitted sorts and membership timestamps were ambiguous | Include disk usage and qualify user columns. Verify both orderings against saved records. | `f888287` |
| Six account forms called a removed Devise helper | Use the Devise 5 error partial. Test invalid and valid registration, confirmation, recovery and account settings. | `890f3cb` |
| OAuth callback could reach Rails without an identity on the first request | Initialize the OmniAuth prefix before lazy route loading. The previously failing seed 65355 passed with a simulated GitHub identity. | `0c788ec` |
| Legacy map status rendering and GDAL projection syntax failed on the upgrade path | Use plain responses and the supported EPSG identifier. Restored the request and GDAL test baseline. | `3eabef1` |
| Rails upgrade broke record updates, spatial ordering and loading historical audits | Replace removed update methods, quote spatial ordering and permit the specific historical audit types. Read legacy audit fixtures without rewriting records. | `37c9d8f`, `2eef3fd` |
| Token authentication needed to preserve API clients across the upgrade | Retain user ID and token headers and accept numeric JSON IDs. Test valid and invalid credentials and role checks. | `9abfebe`, `cec7a19` |
| Test fixtures could claim a warp without a raster and leak crop artifacts | Use real raster fixtures where an index requires them and isolate crop files. These were test defects. | `3eabef1`, `b7a25df` |

Related feature work in `dc0a805` adds independent signup, groups and comments switches. Existing installations default to enabled. Disabling features is optional and does not repair historical data.

### Local Docker Compose findings

| Defect | Correction and verification | Commit |
|---|---|---|
| A Dutch request left the thread in Dutch, changing later rectification errors and a forked import worker’s validation log | Scope the locale to the request with `I18n.with_locale`. A regression test rendered a Dutch page from a Japanese caller and verified that the caller returned to Japanese. It failed before the fix. | `e1200c0` |
| The non-root Rails process could not create `/app/db/imports` to store CSV attachments | Provision the directory with application ownership. Compose persists CSV metadata and import logs in separate volumes. API and background import tests passed, including missing scans and rejected rows. | `25212bb` |
| Chromium intermittently missed CSV navigation, the mosaic title and transformation controls | An external font request blocked rendering for 11 seconds on the isolated network. Restrict test browser DNS to local hosts and wait for the control-point and advanced panels to finish sliding before interacting. Replayed both failing browser seeds without increasing timeouts. | `25212bb` |

## HFMaps operations already completed

| Problem | Evidence from the original intervention |
|---|---|
| Puma held an unlinked log of about 4 GB | Archived it, configured daily rotation with 14 retained logs and verified reopening by the master and four workers. A successful WMS request reached the new log. Root utilization fell from 86% to 79%. |
| Nightly dumps contained the legacy HistoryForge database | Changed the job to back up MapWarper with nine successful daily backups retained. Verified the first archive by checksum and isolated restore, including 1,777 maps, 167 mosaics and 17,465 control points. |

On December 28, cron logs and archive readback confirmed both December 27 and 28 midnight runs. The December 28 dump restored locally in a disposable PostgreSQL 17.12 / PostGIS 3.7.1 instance. All seven counts matched production, including 1,697 memberships, 365 users, 177,269 audits and 1,647 populated map geometries. Nine-date pruning has not yet been exercised.

## Replacement-server repair order

Use a verified restore with writes paused. Review each task's audit before approving changes. Repeat after the final restore.

1. Apply migrations and verify EPSG:4326 on both bounds columns.
2. Run `warper:map_updatebbox` for the 30 incomplete map geometries. Check the remaining candidate count and geographic search.
3. Verify and, if still missing, regenerate **Elmira-Sanborn_P6(b)** (593) in **Elmira 1903 Sanborn** (64). The rehearsal on `hfmaps-next` used the original pixel crop, 12 hard points, first-order affine transformation and bilinear resampling. The February 5, 2021 bounds describe an earlier three-point fit. The February 9 edits place the Doane and Jones lumber yard clear of the neighboring rail corridor. All 64 sheets were indexed and mosaic WMS matched the individual map over the mill. Recheck the inputs after the final restore.
4. Run `warper:repair_overviews[534,1606]` for **Ithaca Sanborn Page 30** (1:64) and **1891 Right Fill 2** (1:4). Verify full-resolution pixel equality.
5. Audit all mosaics with `warper:repair_mosaic_indexes`. Reconcile 49 deleted-sheet references across **Auburn Sanborns 1904** (52), **Auburn Sanborn Atlas 1904** (59), **Manual Example** (77) and **1990 Census Tracts for WH** (356). Check six historical absolute paths. Verify all five active Walnut Hills census overlays after the rebuild.
6. Exercise real Forge overlays and compare rendered pixels and request errors after cutover.

**Source files awaiting disposition.** Review **Map of the City of Auburn, New York, 1916** (743, replacement 744), **Crandall Maps 1899 Sheet 1** (1192, indexed copy 1270), **Schenectady Great Lots** (1870, apparent replacement 1871) and **1952 Duanesburg/Princetown NY** (2489, incomplete record). No direct dependency was found in the nine public Forge lists checked. Preserve the records pending review.

**Extra source TIFF.** Preserve `1940_city_top.png.tif`, its sidecar and the original PNG and thumbnail under `uploads/2537/`. Both decoded bands matched the PNG by SHA-256. The active **Schdy County 1940 EDs City Top** (2538) uses a different crop of the same image. Its 15 control points depend on that crop.

## Verification record

At `53974a8`, 203 regular tests (1,895 assertions, seed 20988) and six Chromium tests (167 assertions, seed 15854) passed locally with no failures, errors or skips. KML request tests checked 26 invalid inputs on each endpoint, draw order and precision limits, and valid WMS imagery.

At `72b6f91`, 200 regular tests (1,647 assertions, seed 39515) and six Chromium tests (167 assertions, seed 16363) passed locally with no failures, errors or skips. The sign-in recovery tests ran with CSRF protection enabled.

At `4097b9a`, 196 regular tests (1,619 assertions, seed 43389) and five Chromium tests (160 assertions, seed 10306) passed locally with no failures, errors or skips. A separate Chromium check rendered 276 of 276 outlines with the exact expected IDs and no requests to the paginated map list. The same size mosaic showed 50 outlines before the fix.

At `1cd4a03`, the local Compose suite passed 195 regular tests (1,615 assertions, seed 71) and three Chromium tests (151 assertions, seed 46568) with no failures, errors or skips. The thumbnail and missing target regressions were exercised by request tests.

At `25212bb`, the Compose run passed 191 regular tests (1,541 assertions, seed 30105) and three Chromium tests (151 assertions per run, seeds 51552, 7058 and 9110). All runs had zero failures, errors or skips. The browser tests used Capybara with Rails, PostGIS and the Python renderer. They did not exercise Caddy or public TLS.

For the control-point fix, 186 regular tests (1,480 assertions) and three Chromium tests (146 assertions) passed locally. A separate run of 16 model and request tests (101 assertions) included the additional pre-GDAL check added after the full run started. All three runs had zero failures, errors or skips.

At the feature-flag checkpoint, 177 regular tests and three Chromium tests passed locally. After the final sorting and OAuth changes, 19 focused tests passed with seed 65355. These are overlapping runs. No production application rollout, live OAuth provider test or Google Earth test is implied.
