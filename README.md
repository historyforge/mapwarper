# MapWarper

MapWarper is an open source application for **geo-rectifying historical maps**.
It lets you line up a scanned map with a modern basemap so you can compare
the same place across time.

The original [MapWarper](https://mapwarper.net/) is based on
[timwaters/mapwarper](https://github.com/timwaters/mapwarper).
This modern version runs at [HistoryForge Maps](https://maps.historyforge.net)
and stays faithful to the original map editing and rectification workflow.

Upgrading an existing installation may take more than pulling the latest
code and redeploying. Review the database, map storage and rendering
requirements before switching over.

Each installation can independently [turn off public signup, groups,
comments and API access](#optional-features).

## How rectification works

1. Upload a scan and find the area it covers on the reference map.
2. Mark the same landmarks on both maps. Each pair of matching locations
   forms a control point. A street intersection that hasn’t moved is a good
   place to start.
3. If needed, trace the sheet’s edge to exclude margins. Rectify the map.
   MapWarper uses the control points to stretch and align the scan with
   the reference map.

![MapWarper interface](app/assets/images/Screenshot_MapWarper.png)

You can join adjacent sheets into a mosaic to see a whole atlas as one map.
Download an individual rectified map as a GeoTIFF for use in a GIS. Display
maps and mosaics in other applications using the Web Map Service (WMS)
or XYZ tiles. See the
[API documentation](README_API.md) for programmatic access.

## Why MapScript runs in Python

For years, MapWarper was stuck on Rails 4.2 because it relied on
`ruby-mapscript`, the Ruby bindings for MapServer. Security vulnerabilities
accumulated across the aging stack, and the transition to post-quantum
cryptography made it increasingly important to keep the underlying security
libraries up to date. Staying on that stack was no longer tenable.

We moved WMS and tile rendering into a separate Python service that uses
MapServer’s Python MapScript bindings. Docker Compose starts and manages
the renderer alongside Rails. This let us upgrade to Rails 8.1 and Ruby 4.1
while keeping the same public map URLs.

Rails still uses GDAL to rectify scans and build mosaic indexes. When a
requested image is missing from the Rails cache, Rails asks the renderer
for it over a private Unix socket. The renderer has read-only access to the
same GeoTIFFs and mosaic indexes as Rails.

## Run locally with Docker Compose

Use Docker with Compose v2 (tested on 2.18.1) and OpenSSL. The local
project runs Rails 8.1 on Ruby 4.1 in production mode with a separate Python
MapScript service, PostgreSQL 19 with PostGIS, and Caddy. Only Caddy publishes
ports, both on IPv4 loopback. This setup is for an isolated local database.

**Upgrading from PostgreSQL 17:** Back up the database before recreating
the database container. The PostgreSQL 19 image uses a new Compose volume
(`postgres19`) mounted at `/var/lib/postgresql`. Compose leaves the old
`postgres` volume intact. A new cluster starts empty. For a populated
installation, plan a PostgreSQL dump and restore with PostGIS and verify
the restored maps and users before resuming writes. Never point PostgreSQL
19 at the version 17 data directory.

From the repository root on first install:

```sh
bin/compose-init
docker compose build
docker compose up -d --wait db renderer
docker compose run --rm --no-deps web bundle exec rails db:prepare
docker compose up -d --wait
```

`bin/compose-init` creates a private, Git-ignored `.env` and refuses to
overwrite it. If you already have one, add the three values shown in that
script using fresh random secrets. Keep them with this installation. The
database credentials take effect when PostgreSQL initializes its volume.
The web process uses a separate non-superuser role.

Open [MapWarper](http://localhost:8080). Public signup is closed. To create
a confirmed local administrator, run the following interactive command once.
No outbound mail, social sign-in or external map service keys are configured.

```sh
docker compose exec web bundle exec rails runner docker/create-admin.rb
```

Caddy also serves `https://localhost:8443` with its local certificate authority.
To verify TLS without changing system trust, run:

```sh
mkdir -p tmp
docker compose cp proxy:/data/caddy/pki/authorities/local/root.crt tmp/compose-root.crt
curl --fail --cacert tmp/compose-root.crt https://localhost:8443/up
```

Check status with `docker compose ps` and logs with `docker compose logs -f`.
Stop with `docker compose down` and resume with `docker compose up -d --wait`.
Keep the named volumes. Removing volumes deletes the database, source images,
uploads, indexes, import metadata and logs, retained failed uploads and Caddy state. Source code is
copied at build time. After code changes, rebuild, prepare the database and
restart using the first-install sequence after `bin/compose-init`.

After uploading and rectifying a map, check a real WMS request. Health probes only
check Rails boot, database access and the renderer's HTTP interface.

For a public installation, the local proxy configuration and host settings
must be replaced with the real domain, HTTP-to-HTTPS redirects and public
certificate issuance. Do not expose the local stack to the Internet.

See the [HistoryForge production runbook](deploy/hfmaps/README.md) for
site configuration and backups. The [rehearsal runbook](deploy/hfmaps-next/README.md)
is for a separate test server. Its installer overwrites production settings.

## Optional features

The [HistoryForge production configuration](deploy/hfmaps/application.yml)
keeps groups enabled and disables public signup, comments and the v1 API.

```yaml
production:
  public_signup_enabled: false
  groups_enabled: true
  comments_enabled: false
  api_enabled: false
```

* Set `public_signup_enabled` to `false` to hide registration and block new
  accounts. Existing users can still sign in and recover passwords.
  First-time OAuth callbacks return HTTP 403.
* Set `groups_enabled` to `false` to hide groups and disable group and
  membership routes.
* Set `comments_enabled` to `false` to hide comments on maps and mosaics
  and disable submission and moderation.
* Set `api_enabled` to `false` to close all `/api/v1` routes, including the
  guide and token endpoints. This also hides the guide links and disables
  OAuth token delivery to external windows. Browser sign-in, the editor,
  WMS, XYZ tiles and exports remain available. Existing tokens are retained.

Disabled pages and write routes return HTTP 404. Existing data is preserved.
Use unquoted YAML booleans. Each setting defaults to `true` if omitted.

To change these settings with Compose, edit the existing `production` section in
[docker/application.yml](docker/application.yml), then run
`docker compose up -d --build --wait web`. The image includes this file as
`config/application.yml`. HistoryForge mounts its own copy at runtime.

### OAuth sign-in

If you supply provider credentials and a custom sign-in page, set `BASE_URL`
to the public hostname with an optional port, such as `maps.example.org`.
OmniAuth checks the request host against that hostname. With OmniAuth 2,
start sign-in with a form that posts to `/u/auth/<provider>` and includes
the Rails authenticity token. Replace any older GET links. The provider
callback remains at `/u/auth/<provider>/callback`.

## Running the Rails tests

### Docker Compose

With the local secrets initialized, run these commands from the checkout.
The test project has its own PostGIS database, renderer, socket and volumes.
Its default command reloads the test schema and runs the regular and system
suites. Keep the project name separate from the running application.

```sh
docker compose -p mapwarper-test -f docker-compose.yml -f docker-compose.test.yml build db renderer test
docker compose -p mapwarper-test -f docker-compose.yml -f docker-compose.test.yml run --rm test
docker compose -p mapwarper-test -f docker-compose.yml -f docker-compose.test.yml down
```

Rebuild after changing application code. Tests are mounted read-only from the
checkout. Capybara serves Rails inside the test container. Chromium runs as
the unprivileged application user with its browser sandbox disabled because
Docker Desktop blocks namespace creation. The test network is internal and
the browser is for trusted local tests only. This suite does not exercise
Caddy or production TLS.

### Without Docker

Install Python 3, Gunicorn, and MapServer's Python MapScript module in the same
Python environment. On Debian, the packages are `gunicorn` and
`python3-mapscript`. The renderer also needs read access to the GeoTIFFs and
mosaic tile indexes that Rails uses.

Start the renderer in a separate terminal:

```sh
mkdir -p tmp
bin/mapwarper-renderer
```

The launcher starts two single-request workers by default. Each worker imports
MapScript once. Set `MAPSCRIPT_WORKERS` on the renderer to change the worker count,
or set `MAPSCRIPT_PYTHON` there to select a different interpreter. A stuck render
is limited by Gunicorn's 30-second worker timeout.

Run Rails and the renderer under the same service account. They communicate
only over a private Unix socket at `tmp/mapscript.sock`. To change the location,
set `MAPSCRIPT_SOCKET` to the same absolute path in both processes. Its parent
directory must already exist and be writable by the service account. The
renderer accepts local raster paths from Rails, so keep the socket private.
Rails serves the existing WMS and XYZ URLs and uses the renderer on cache
misses.

```sh
curl --fail --unix-socket tmp/mapscript.sock http://localhost/health
```

Use a local test database with PostGIS and have GDAL, ImageMagick, and `file`
available on `PATH`. Load the schema into the test database, then run both suites:

```sh
RAILS_ENV=test bundle exec rails db:schema:load
bundle exec rails test
bundle exec rails test:system
```

Install Chrome or Chromium and a matching ChromeDriver for the system suite.
ChromeDriver must be on `PATH`. The browser suite covers CSV control-point
import and placing points by clicking both map panes. It rectifies and publishes
the map, checks its public tile, and adds the map to a mosaic. It then uses the
mosaic's advertised WMS endpoint to request capabilities and render a raster
without a login. For disposable Linux test containers that run Chrome as root,
set `MAPWARPER_CHROME_NO_SANDBOX=1`.

## Production cache

MapWarper uses Rails `MemoryStore` by default, with **128 MiB per Puma
process** shared across threads. Set `MAPWARPER_CACHE_SIZE_MIB` to a positive
whole number to change it. To use Rails `FileStore`, set
`MAPWARPER_CACHE_STORE=file` and unset `MAPWARPER_CACHE_SIZE_MIB`.
The file store has **no automatic size limit**.

See [Choosing and sizing the production cache](CACHE.md) for a decision
guide, a worked memory budget, deployment steps and the HFMaps measurements
behind the default.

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
