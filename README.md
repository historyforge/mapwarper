# Map Warper

Mapwarper is an open source map geo-rectification, warping and georeferencing application.
It enables a user to upload an image, a scanned map or aerial photo for example, and by placing control points on a reference map and the image, to warp it, to stretch it to fit.

![Map Warper screenshot of main interface](/app/assets/images/Screenshot_MapWarper.png?raw=true "Map Warper screenshot of main interface")

The application can be seen in use at http://mapwarper.net for public use and in library setting at http://maps.nypl.org

The application is a web based crowdsourced geospatial project that enables people and organisations to collaboratively publish images of maps online and digitize and extract vector information from them.

Users rectify, warp or stretch images of historical maps with a reference basemap, assigning locations on image and map that line up with each other. Often these historical maps were in big paper books, and so for the first time they can be stitched together and shown as a whole, in digital format.

Users can crop around the maps, and join them together into mosaics (previously called layers).

By georeferencing the images, they can be warped or georectified to match the locations in space, and used in GIS software and other services. One such use of these warped maps is an application that that helps people digitize, that is, trace over the maps to extract information from them. For example, buildings in 18th Century Manhattan, details changing land use, building type etc. This application is called the Digitizer.

The application runs as a Ruby on Rails application using a number of open source geospatial libraries and technologies, including PostGIS, Mapserver, Geoserver, and GDAL tools.

The resulting maps can be exported as a PNG, GeoTIFF, WMS, Tiles, and KML for use in many different applications.

Groups of maps can be made into "mosaics" that will stitch together the composite map images.

## Features

* Upload image by file or by URL
* Find and search maps by geography
* Adding control points to maps side by side
* Crop maps
* User commenting on maps
* Align maps from similar
* Create mosaics from groups of maps
* Login via Github / Twitter / OpenStreetMap / Wikimedia Commons
* OR signup with email and password
* Export as GeoTiff, PNG, WMS, Tile, KML etc
* Preview in Google Earth
* User Groups
* Map Favourites
* Social media sharing
* Bibliographic metatadata creation and export support
* Multiple georectfication options
* Keyboard shortcuts for map controls (save point etc)
* Automagic placement of points based on transform
* Import CSV of Control points to a map
* Download CSV of control points
* API
  * JSON API Specifications
* Admin tools include
  * User statistics
  * Activity monitoring
  * User administration, disabling
  * Roles management (editor, developer, admin etc)
  * Batch Imports
* Caching of WMS and Tile via Redis
* i18n support
  * English
  * Dutch
  * Japanese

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

The renderer reads the same TIFFs and mosaic indexes as Rails at identical
paths on read-only mounts. A private socket connects them. Check a real WMS
request after uploading and rectifying a map. The health probes alone only
check Rails boot, database access and the renderer's HTTP interface.

For a public installation, the local proxy configuration and host settings
must be replaced with the real domain, HTTP-to-HTTPS redirects and public
certificate issuance. Do not expose the local stack to the Internet.

See the [HFMaps private rehearsal runbook](deploy/hfmaps-next/README.md) for provisioning the separate droplet, mounting TIFF storage and testing the deployment over SSH.

## Historical installation dependencies

Check out the Vagrant section lower down in the readme if you want to get started quickly. Also view the lib/vagrant/provision.sh file to see what needs to get installed.

on Ubuntu 14.04 LTS

```apt-get install -y ruby ruby-dev postgresql-9.3-postgis-2.1 postgresql-server-dev-all postgresql-contrib build-essential git-core libxml2-dev libxslt1-dev imagemagick libmapserver1 gdal-bin libgdal-dev bundler nodejs```

Due to a bug with the gdal gem, you _may_ need to disable a few flags from your ruby rbconfig.rb see https://github.com/zhm/gdal-ruby/issues/4 for more information

Then install the gem files using bundler

```bundle install```

### Ubuntu 16.04 LTS

Mapwarper should work on Ubuntu 16.04 - however there are issues with the Ubuntu package of GDAL and potentially with Mapserver (if not using package Ruby, e.g. RVM)

GDAL needs to be compiled from source to ensure the gdal_rasterize bug is fixed. It should be installed locally and can exist with the package maintainers version. Then point to this newly compiled path in the application.yml file.

See ubuntu16_installnotes for context on the legacy installation.

### WMS and tile rendering

Install Python 3, Gunicorn, and MapServer's Python MapScript module in the same
Python environment. On Debian, the packages are `gunicorn` and
`python3-mapscript`. The renderer also needs read access to the GeoTIFFs and
mosaic tile indexes that Rails uses.

Start the renderer alongside Rails under a process supervisor:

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
bundle exec ruby -Itest test/integration/map_rendering_test.rb
```

Run the endpoint tests with the renderer running, a configured test database,
and GDAL on PATH. GDAL is still required for rectification and tile indexes.

## Production cache

Rails caches rendered WMS and XYZ images and other Rails cache entries in
memory. Each Puma process has a **128 MiB** budget shared by all its threads.
Entries are evicted as the cache fills. Restarting a process clears its cache.
Allow for a separate budget per worker, plus Rails and rendering overhead.

Set `MAPWARPER_CACHE_SIZE_MIB` to a positive whole number of MiB in the web
process environment or Compose `.env` file. For example, to use 64 MiB, add
`MAPWARPER_CACHE_SIZE_MIB=64` and recreate the web service with
`docker compose up -d --force-recreate web`. Omit the variable for the default.
An empty or invalid value prevents startup.

When upgrading from the file store, existing files under `tmp/cache/rails`
are no longer used. Remove them only after all processes using the old store
have stopped.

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

Use a local test database with PostGIS and have GDAL, ImageMagick, and `file`
available on `PATH`. Start the renderer as described above before running the
tests. Load the schema into the test database, then run both suites:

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

## Configuration

Create and configure the following files

* `config/secrets.yml`
* `config/database.yml`
* `config/application.yml`

In addition have a look in `config/initializers/application_config.rb `for some other paths and variables, and `config/initializers/devise.rb `for devise and omniauth

### Optional features

Set any of these keys to `false` in the relevant environment in `config/application.yml` and restart Rails. Each defaults to `true` when omitted. Use unquoted YAML booleans.

* `public_signup_enabled` controls the registration form and new account creation. Existing accounts can still sign in, including through OAuth, and use account settings and password recovery. First-time OAuth callbacks return HTTP 403 when signup is closed.
* `groups_enabled` controls group and membership routes.
* `comments_enabled` controls map and mosaic comment tabs, comment submission and moderation.

Disabled pages and write routes return HTTP 404. Disabling a feature preserves its data.

## Database creation

Create a postgis database

` psql mapwarper_development -c "create extension postgis;" `

## Database initialization

Creating a new user

    user = User.new
    user.login = "super"
    user.email = "super@example.com"
    user.password = "your_password"
    user.password_confirmation = "your_password"
    user.save
    user.confirmed_at = Time.now
    user.save

    role = Role.find_by_name('super user')
    user = User.find_by_login('super')

    permission  = Permission.new
    permission.role = role
    permission.user = user
    permission.save

    role = Role.find_by_name('administrator')
    permission = Permission.new
    permission.role = role
    permission.user = user
    permission.save

## WMS/Tile Caching

To enable caching, install Redis and enable caching in the environment file. You may want to configure the redis.conf as appropriate to your server.
For example turning off saving to disk and setting a memory value for LRU  "maxmemory 2000mb" "maxmemory-policy allkeys-lru" keeps the redis server having 2gig and expires keys based on a least used algorithm.


## Development

Via Vagrant - There is a vagrantfile you can use this uses a provision script in lib/vagrant. Type

    vagrant up

to get and install the virtual machine - this will also install the libraries and depencies and ruby gems for mapwarper into the virtual machine. See the file in lib/vagrant/provision.sh for more details about this process

After that runs, type vagrant ssh to login and then you can

    cd /srv/mapwarper
    rails c

Create a user in the console, as shown above and then exit

    rails s -b 0.0.0.0 -p 3000

to start the server, running on port 3000

Note that there may be some hoops to jump through if you choose to use the ubuntu 16 vagrant option.

##I18n Locales / Translations

You might want to use LocaleApp to assist with translations.

See the [mapwarper](http://www.localeapp.com/projects/public?search=mapwarper) project.


## API

See README_API.md for API details
