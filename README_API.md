# MapWarper API v1

Use the API to find historical maps, georeference scanned sheets and serve
the results as tiles or through a Web Map Service (WMS). The web interface
calls a collection of sheets a **mosaic**. The API calls it a **layer**.

[Search](#search) · [Authentication](#authentication) · [Maps](#maps) ·
[Control points](#control-points) · [Masks and rectification](#masks-and-rectification) ·
[Mosaics](#mosaics) · [Users and activity](#users-and-activity) ·
[Imports](#imports) · [Cleanup](#cleanup)

## Search

The API is enabled by default. Set `api_enabled: false` in the active
environment in `config/application.yml` and restart Rails to return 404
for all `/api/v1` requests, including this guide. HistoryForge Maps disables
the API. WMS and XYZ tiles remain available independently.

Try a public search on an API-enabled installation. The examples use the
local Docker Compose stack.
This Bash example uses curl and jq to print the first five matching map IDs
and titles. An empty result means no matching sheets were found.

```bash
set -o pipefail
api=http://localhost:8080/api/v1
curl -fsS -G "$api/maps.json" --data-urlencode 'query=Ithaca' -d per_page=5 |
  jq -r '.data[] | [.id, .attributes.title] | @tsv'
```

Paths below are relative to `/api/v1` unless stated otherwise. For a single
resource, `data` is an object. For a list, it is an array. Read fields from
`attributes`, URLs from `links` and associations from `relationships`.
IDs in responses are strings. Map, layer and control point lists include
`meta.total_entries` and `meta.total_pages`.

| GET | Filters | Sort keys |
| --- | --- | --- |
| `/maps.json` | `query` searches `title` by default. Other text fields include `description`, `publisher` and `authors`. Use `show_warped=1` for warped or published maps. | `updated_at`, `created_at`, `title`, `status` |
| `/layers.json` | `query` searches `name` by default. Use `field=description` to search descriptions. | `updated_at`, `created_at`, `name`, `percent` (excludes empty mosaics) |
| `/gcps.json` | `map_id` limits results to one sheet. | `updated_at`, `created_at`, `map_id`, `lat`, `lon`, `x`, `y` |

These lists accept `page` (starting at 1), `per_page` (default 50),
`sort_key` (default `updated_at`) and `sort_order` (`desc` or `asc`).
For maps and layers, set `field` to select a search field. Use
`bbox=west,south,east,north` in decimal degrees to find intersecting sheets,
or add `operation=within` for bounds wholly inside the box.

## Authentication

The remaining examples form one walkthrough. **Use a disposable installation**
with a confirmed account and run the blocks in order in the same Bash session
from the repository root. Stop if a command fails. The walkthrough creates
and deletes records. The administrator examples are optional.

Use HTTPS for remote connections. The loopback URL below targets the
local Compose stack. Sign-in rotates the account's token, invalidating previous
tokens. Keep credentials and tokens out of URLs, shell history and logs.

```bash
api=http://localhost:8080/api/v1
read -r -p 'Email: ' email
read -rs -p 'Password: ' password
printf '\n'
session=$(printf '%s' "$password" |
  jq -Rs --arg email "$email" '{user:{email:$email,password:.}}' |
  curl -fsS -H 'Content-Type: application/json' --data-binary @- "$api/auth/sign_in.json")
unset password
user_id=$(jq -er '.data.id' <<<"$session")
token=$(jq -er '.meta.auth_token' <<<"$session")
unset session

warper() {
  printf 'X-User-Id: %s\nX-User-Token: %s\n' "$user_id" "$token" |
    curl -fsS -H @- "$@"
}
warper "$api/auth/validate_token.json" | jq -e '.data.id'
```

Send both headers on each authenticated request. `POST /auth/sign_in.json`
accepts a nested `user` object. `GET /auth/validate_token.json` returns the
user and token on success. Sign out at the end to revoke the token.

The examples use `curl -f` to report HTTP errors through the exit status. To inspect
an error response, use `--fail-with-body` on curl 7.76 or newer. Check for
401 on denied access, 404 for missing resources and 422 for invalid input.
Error bodies vary by endpoint.

## Maps

Upload the repository's 100 × 70 pixel sample as multipart form data.
The original filename must be unique. A second upload of the same filename
returns 422 while the first map exists.
The coordinates below are illustrative and specific to this exercise.

```bash
map_id=$(warper "$api/maps.json" \
  -F 'data[type]=maps' -F 'data[attributes][title]=Ithaca sample' \
  -F 'data[attributes][upload]=@test/fixtures/data/100x70map.png' |
  jq -er '.data.id')
sheet="$api/maps/$map_id"
curl -fsS "$sheet.json" | jq '.data.attributes'
warper -X PATCH "$sheet.json" -H 'Content-Type: application/json' \
  -d '{"data":{"type":"maps","attributes":{"description":"Practice sheet"}}}' |
  jq -e '.data.attributes.description'
```

| Method and path | Access and result |
| --- | --- |
| `GET /maps/:id.json` | Public. Returns a sheet with links and related records. |
| `GET /maps/:id/status.json` | Public. Returns a plain text status, even with the JSON suffix. |
| `POST /maps.json` | Signed in. Creates a sheet and returns 201. |
| `PATCH /maps/:id.json` | Owner or editor. Send only the attributes to change. |
| `DELETE /maps/:id.json` | Owner or editor. Deletes the sheet. |
| `PATCH /maps/:id/publish.json` | Administrator. Requires a warped map. |
| `PATCH /maps/:id/unpublish.json` | Administrator. Requires a published map. |

For create and update, put the plural resource name in `data.type` and fields
in `data.attributes`. Map fields include `title`, `description`, `tag_list`,
`map_type`, `subject_area`, `unique_id`, `source_uri`, `call_number`, `publisher`,
`publication_place`, `authors`, `date_depicted`, `issue_year`, `scale`,
`metadata_projection`, `metadata_lat` and `metadata_lon`.

## Control points

Each ground control point (GCP) pairs a pixel position measured from the
top left of the image with longitude and latitude in decimal degrees.

```bash
add_point() {
  warper "$api/gcps.json" -d 'data[type]=gcps' \
    -d "data[attributes][map_id]=$map_id" \
    -d "data[attributes][x]=$1" -d "data[attributes][y]=$2" \
    -d "data[attributes][lon]=$3" -d "data[attributes][lat]=$4" |
    jq -er '.data.id'
}
add_point 10 10 -76.51 42.45
add_point 90 10 -76.49 42.45
add_point 10 60 -76.51 42.44
add_point 90 60 -76.49 42.44
curl -fsS "$sheet/gcps.json" | jq '.data[].attributes'
```

| Method and path | Purpose |
| --- | --- |
| `GET /maps/:id/gcps.json` | List points and error estimates for a map, including `meta.map_error`. |
| `GET /gcps/:id.json` | Read one point. |
| `POST /gcps.json` | Add a point using `map_id`, `x`, `y`, `lon` and `lat`. |
| `PATCH /gcps/:id.json` | Update fields with `data.type` set to `gcps`. |
| `DELETE /gcps/:id.json` | Remove a point. |
| `POST /gcps/add_many.json` | Editor only. Send a top-level `gcps` array of objects with `mapid`, `x`, `y`, `lon`, `lat` and optional `name`. |

Reads are public. Writes require sign-in. The bulk endpoint uses `mapid`
where the single-point endpoint uses `map_id`.

## Masks and rectification

A draft outlines the part of the scan to keep. Applying it selects the
mask for rectification. OpenLayers GML uses a **bottom-left** pixel origin.
This example saves the sample rectangle, applies it and warps the sheet.

```bash
warper "$sheet/mask.json" --data-urlencode 'output@test/fixtures/data/rectangle.gml.ol' |
  jq -e '.data.id'
warper -X PATCH "$sheet/crop.json" | jq -e '.data.attributes.mask_status'
warper -X PATCH "$sheet/rectify.json" \
  -d 'use_mask=true&transform_options=p1&resample_options=bilinear' |
  jq -e '.data.links | {geotiff, tiles, wms}'
curl -fsS "$sheet/status.json"
```

| Method and path | Effect |
| --- | --- |
| `GET` the map's `links.mask` URL | Public. Returns the latest draft as GML, or 404 if absent. |
| `POST /maps/:id/mask.json` | Save GML in the `output` form field as a draft. |
| `PATCH /maps/:id/crop.json` | Apply the saved draft. |
| `DELETE /maps/:id/mask.json` | Clear both draft and applied masks. |
| `PATCH /maps/:id/rectify.json` | Generate new imagery. Set `use_mask=true` to use the applied mask. |
| `PATCH /maps/:id/mask_crop_rectify.json` | Save `output`, apply it and rectify with the mask. |

All writes require sign-in. Changing a mask alone leaves the last rendered
image in place. Rectify again to update it. Both rectification routes accept
`transform_options` and `resample_options` as top-level parameters.

* `auto` (default), `p1` (affine) and `tps` (thin plate spline) require at
  least three control points. Use six or more for `p2` and ten or more for
  `p3`. Spread the points across the sheet. Collinear points cannot define
  an affine transformation.
* Resampling choices are `near` (default), `bilinear`, `cubic` and `cubicspline`.

Administrators can optionally publish and then unpublish the sample sheet.

```bash
warper -X PATCH "$sheet/publish.json" | jq -e '.data.attributes.status'
warper -X PATCH "$sheet/unpublish.json" | jq -e '.data.attributes.status'
```

## Mosaics

Create a mosaic containing the sample sheet. Put `map_ids` directly under
`data`, alongside `attributes`. On update, this array **adds** sheets.
Use `remove_map` to detach one.

```bash
layer_id=$(warper "$api/layers.json" -d 'data[type]=layers' \
  -d 'data[attributes][name]=Practice mosaic' -d "data[map_ids][]=$map_id" |
  jq -er '.data.id')
mosaic="$api/layers/$layer_id"
curl -fsS "$mosaic/maps.json" | jq -e '.data[].attributes.title'
curl -fsS "$mosaic.json" | jq -er '.data.links.wms'
```

| Method and path | Access and purpose |
| --- | --- |
| `GET /layers/:id.json` | Public. Read a mosaic and its links. |
| `GET /layers/:id/maps.json` | Public. Search sheets in this mosaic. |
| `GET /maps/:id/layers.json` | Public. Find mosaics containing this sheet. |
| `POST /layers.json` | Signed in. Supply `name` and optionally `description`, `source_uri` and `depicts_year`. |
| `PATCH /layers/:id.json` | Owner or editor. Use `data.type=layers` and include `data.attributes`. |
| `PATCH /layers/:id/remove_map.json` | Owner or editor. Send `map_id` at the top level. |
| `PATCH /layers/:id/toggle_visibility.json` | Administrator. Invert the visibility flag. |
| `PATCH /layers/:id/merge.json` | Administrator. Move sheets to `dest_id`, leaving the source mosaic empty. |
| `DELETE /layers/:id.json` | Owner or editor. Delete the mosaic. |

### Imagery and geometry

Read `data.links` after rectification. A warped or published map can expose
`geotiff`, `png`, `aux_xml`, `kml`, `tiles` and `wms`. Mosaics with rectified
sheets expose `kml`, `tiles` and `wms`. The WMS URL requests GetCapabilities.
Use the advertised layer names and supported projections for GetMap.

Replace all three XYZ placeholders (`{z}`, `{x}` and `{y}`) with integers.
Zoom ranges from 0 through 30. Each axis runs from 0 through 2^z − 1.
Invalid coordinates return 400. A mosaic with no rectified sheets returns
204 for imagery requests.

Map and layer lists and detail routes also accept `.geojson`. These legacy
responses omit the usual links and pagination. The serializers encode
polygon coordinates as a string, which may be empty for missing bounds.
Check the shape before passing it to a GeoJSON reader.

## Users and activity

All these requests require sign-in. Activity lists accept `page` and
`per_page` (default 50) and show the newest events first.

```bash
warper "$api/users/$user_id.json" | jq -e '.data.attributes.login'
warper "$api/activity/maps/$map_id.json" | jq -e '.meta.total_entries'
```

| GET | Result |
| --- | --- |
| `/users/:id.json` | One user and associated roles. |
| `/users.json` | Administrator only. 30 users per page. Send `query` with `field` set to `login`, `email` or `provider`. |
| `/activity.json` | All recorded activity. |
| `/activity/maps.json` | Map changes. |
| `/activity/maps/:id.json` | Changes to one map. |
| `/activity/users/:id.json` | Changes by one user. |
| `/stats.json` | Administrator only. Counts by user, sorted by `total_count` descending by default. |

## Imports

Administrators can batch import scans already placed in the server's
`import_maps_sftp_path` directory. Upload a CSV as multipart metadata.
The CSV references the scans by filename. A matching nonblank `uuid`
identifies a map already imported. A missing source file fails the import.

### CSV metadata format

Use a header row, commas and double quotes around values containing commas.
This is the sample in `test/fixtures/data/imports/import_one.csv`.

```csv
uuid,filename,title,description,date_depicted,source_uri,tag_list
12304,100x70map.png,"old's Map","Description, with comma",1932,https://example.com/23,"old,maps,demo"
```

Other columns include `published_date`, `reprint_date`, `subject_area`,
`publisher`, `authors`, `scale`, `publication_place`, `metadata_projection`,
`lat` and `lon`. Use a complete `published_date` to derive the issue year.

Optional administrator exercise. This registers the metadata and removes
the unused import without starting a job.

```bash
import_id=$(warper "$api/imports.json" -F 'data[type]=imports' \
  -F 'data[attributes][name]=Practice import' \
  -F 'data[attributes][metadata]=@test/fixtures/data/imports/import_one.csv;type=text/csv' |
  jq -er '.data.id')
warper "$api/imports/$import_id.json" | jq -e '.data.attributes.status'
warper -X DELETE "$api/imports/$import_id.json" | jq -e '.data.id'
```

| Method and path | Purpose |
| --- | --- |
| `GET /imports.json` | List imports. Defaults to 50 per page, newest first. |
| `POST /imports.json` | Register `name`, `metadata` and optional `layer_ids` array under `data.attributes`. |
| `PATCH /imports/:id.json` | Update the same fields using `data.type=imports`. |
| `PATCH /imports/:id/start.json` | Start processing in the background. |
| `GET /imports/:id.json` | Check status. Distinguish `ready`, `running`, `finished` and `failed`. |
| `GET /imports/:id/maps.json` | List maps associated with the import. |
| `DELETE /imports/:id.json` | Delete the import record. |

## Cleanup

Only run the delete requests for the practice resources created above.
`DELETE /auth/sign_out.json` invalidates the token.

```bash
warper -X DELETE "$mosaic.json" | jq -e '.data.id'
warper -X DELETE "$sheet.json" | jq -e '.data.id'
warper -X DELETE "$api/auth/sign_out.json"
unset token user_id
unset -f warper add_point
```
