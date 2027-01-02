# Run MapWarper in production

Choose one image source for the initial deployment. Both paths use the
same [Compose services](../docker-compose.yml) and persistent data layout.
For local development use [Installation](Installation.md) and [Testing](Testing.md).
For an existing site read [Moving from Rails 4.2](Migrating-from-Rails-4-2.md)
before starting containers.

| Situation | Image source |
| --- | --- |
| Your platform matches a tested HistoryForge release and you run the published code | Pull three GHCR images by digest |
| You maintain a fork, need a different architecture or build your own releases | Build the three targets from your reviewed checkout |

These examples use a dedicated Linux host with the repository's base Compose
file, a new project and a private loopback proxy. Use the site's own runbook
on an existing managed installation. Its configuration and project may differ.

## Prepare the host

Pin a full commit and review the matching Compose file, Dockerfile, proxy
and database initialization. On a fresh host run `bin/compose-init` once
before database initialization. Protect and back up the resulting secrets.
Keep configuration outside the images. Choose a unique, stable project name.
Changing it can silently select new volumes.

```sh
export COMPOSE_PROJECT_NAME=mapwarper-replacement
export COMPOSE_FILE=docker-compose.yml
docker compose config --quiet
```

Keep these variables in effect for every step, including one-off migration
commands. Record the file list and project name in your service configuration
for restarts. Add any reviewed site override after the base file and before
image pins. Verify actual volume identities, permissions and free space.
Avoid printing the full merged configuration into logs because it contains secrets.

## Option A. Use GitHub Container Registry

Choose a successful master push in [Actions](https://github.com/historyforge/mapwarper/actions/workflows/ci.yml).
Confirm **Publish and verify the tested images** succeeded and copy the three
full digest references from that run's summary. Tags use `sha-` followed by
the full commit. Inspect the platform and revision before choosing a release.

For example, [run 53255259383](https://github.com/historyforge/mapwarper/actions/runs/53255259383)
published Linux amd64 images. These are example pins for that run only.
Use the matching revision's files. Record your selected pins together in
`images.yml` in the deployment directory.

```yaml
services:
  web:
    build: !reset null
    image: ghcr.io/historyforge/mapwarper@sha256:0df880a03059d212e043c87c436086d18396c753c4fc177a40b92d02cfa8527a
  renderer:
    build: !reset null
    image: ghcr.io/historyforge/mapwarper-renderer@sha256:2450a83acadda2e7de5aed4fa7d40c65058fab6eba53a1a2d03659e1037dcc32
  db:
    build: !reset null
    image: ghcr.io/historyforge/mapwarper-db@sha256:e921d731bfc298e067f6bbcf805505ab52e92340d532b3790ad84a8e314febcd
```

Use a Compose version that removes **all three** build sections with
`!reset`. The example passed with 2.40.3. Version 2.18.1 retained two
invalid build contexts even though the image list looked right.

```sh
export COMPOSE_FILE="$COMPOSE_FILE:images.yml"
docker compose config --images
docker compose config --format json | jq -e '
  .services | [.web, .renderer, .db] |
  all(has("build") == false and (.image | test("@sha256:[a-f0-9]{64}$")))'
```

Require `true` and compare **each** image with the release summary. Stop if
either check fails. Then pull and inspect the actual images.

```sh
docker compose pull db renderer web redis proxy
docker compose config --images | while read -r image; do
  docker image inspect --format '{{.Os}}/{{.Architecture}} {{json .Config.Labels}}' "$image" || exit 1
done
```

For web, renderer and db require the host platform, the source label
`org.opencontainers.image.source` equal to `https://github.com/historyforge/mapwarper`
and `org.opencontainers.image.revision` equal to the selected commit.
Redis and Caddy use separate upstream images. Skip option B.

## Option B. Build your own production images

Start from a clean checkout at your chosen revision. Use the base file
and site configuration without the GHCR pins. Run [the isolated suites](Testing.md)
on that revision first. Review the [Dockerfile](../Dockerfile) and
[build inputs](../.dockerignore). The web target runs Rails in production
mode. The test target is for disposable test databases only.

```sh
git rev-parse HEAD
git status --short
docker compose build --pull db renderer web
docker compose pull redis proxy
docker compose config --images
```

Record the image IDs with `docker image inspect` for each listed name.
Retain the prior images and configuration for recovery. Base packages can
change between builds. Rehearse with the exact artifacts you will run.
If you build elsewhere, transfer those tested images through your own
registry and pin their digests on the host. Test on the target architecture.

## Start privately and verify

```sh
docker compose up -d --no-build --wait db renderer redis
```

**Existing data** — return to [the restore procedure](Migrating-from-Rails-4-2.md#2-prove-recovery-on-an-isolated-host)
now. Keep web and proxy stopped.

**New empty database only** — prepare the schema, start the services and
create the first administrator interactively.

```sh
docker compose run --rm --no-deps web bundle exec rails db:prepare
docker compose up -d --no-build --wait
docker compose exec web bundle exec rails runner docker/create-admin.rb
```

Before opening traffic, configure the real hostname, HTTPS termination,
redirects, mail, [access settings](Configuration.md) and storage backups.
Keep Redis, the renderer socket and the database off the public network.
The [default Redis cache](Production-cache.md) needs room for 256 MiB plus
overhead. When upgrading an older installation, install the new Compose
definition and start Redis before switching the web image. Explicitly select
`MAPWARPER_CACHE_STORE=memory` to retain per-process memory caching.
Check sign-in, upload, clipping, rectification, a real anonymous tile and
a mosaic WMS image. Restart and verify persistence. Rehearse a matched
database and file restore. Record the exact revision, images and settings.

For updates review migrations, PostgreSQL and PostGIS versions, renderer
compatibility and storage changes before replacing any service. A different
database image cannot upgrade an existing cluster across major versions.
Image rollback alone is safe only while the schema and files remain compatible.

## Prove a backup can bring the site back

1. Pick a recovery point and a different, isolated host. Block outbound
   mail, scheduled jobs and public traffic. Give the exercise its own database
   and storage. Record the start time.
2. Restore the matching release, configuration, database and files using
   [the recovery checklist](Migrating-from-Rails-4-2.md#2-prove-recovery-on-an-isolated-host).
   For disaster recovery, start with the backed-up revision. Keep upgrades
   out of this exercise.
3. Compare the saved manifest with restored checksums, counts and IDs.
   Open a known sheet, reload its control points and draft, and render a
   fresh mosaic request across a seam. Verify the expected image content.
4. Confirm a new upload can be rectified on the isolated copy. Restart and
   fetch it again. Record elapsed time, missing data and the newest recovered
   edit. Compare them with the outage and data loss your site can tolerate.
5. Test that your monitoring reports an overdue or failed backup in the
   rehearsal environment. Retain the evidence privately and repeat the drill
   after changing the storage layout or backup method.

## Diagnose a failed rehearsal

| Symptom | First check |
| --- | --- |
| The site looks newly installed | Stop writes. Compare project name, database identity, mount sources and volume IDs with the manifest before running setup again. |
| Health checks pass but a tile fails | Request a known in-bounds tile, inspect web and renderer logs, and verify the renderer can read that exact TIFF at the path Rails supplied. |
| A map renders but its mosaic has gaps | Compare membership with the index paths, including old absolute paths. [Audit the index](Storage-and-repairs.md#repairing-mosaic-indexes) before accepting repairs. |
| Published imagery looks right but the editor lost a crop | Check for missing draft or applied geometry and legacy GML files shadowing the editor route. Preserve the original files. |
| Sign-in works but a client gets 404 | Check [feature flags](Configuration.md), the requested API version and the proxy route. Confirm the site's intended access policy before changing it. |
