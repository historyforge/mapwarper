# Run locally with Docker Compose

For existing data, start with the [Rails 4.2 migration guide](Migrating-from-Rails-4-2.md).

Use Docker with Compose v2 (tested on 2.18.1) and OpenSSL. The local
project runs Rails 8.1 on Ruby 4.1 in production mode with a separate Python
MapScript service, PostgreSQL 19 with PostGIS, Redis and Caddy. Only Caddy publishes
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
docker compose up -d --wait db renderer redis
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
copied at build time. For development, run [the isolated tests](Testing.md) after editing.
Rebuild the changed services and restart them. For example, for a Rails
change without migrations, run `docker compose up -d --build --wait web`.
For schema changes review pending migrations and back up the local data
before running `docker compose run --rm --no-deps web bin/rails db:migrate`
with the rebuilt image. Restart web after migrating. This local stack runs
in production mode and does not reload code from the checkout.

After uploading and rectifying a map, check a real WMS request. Health probes only
check Rails boot, database access and the renderer's HTTP interface.

For a public installation, the local proxy configuration and host settings
must be replaced with the real domain, HTTP-to-HTTPS redirects and public
certificate issuance. Do not expose the local stack to the Internet.
