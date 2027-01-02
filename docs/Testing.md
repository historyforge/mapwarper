# Running the Rails tests

### Docker Compose

With the local secrets initialized, run these commands from the checkout.
The test project has its own PostGIS database, Redis cache, renderer, socket and volumes.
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

The Redis integration tests require a dedicated disposable Redis server.
Start one in another terminal and export the test URL in the Rails shell.
Never point tests at a shared or production cache.

```sh
redis-server --bind 127.0.0.1 --port 6380 --save "" --appendonly no --maxmemory 256mb --maxmemory-policy allkeys-lru
```

```sh
export MAPWARPER_TEST_REDIS_URL=redis://127.0.0.1:6380/0
```

Use a local test database with PostGIS and have GDAL 3.6 or newer and `file`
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
