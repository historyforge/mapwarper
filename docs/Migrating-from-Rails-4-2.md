# Moving a Rails 4.2 MapWarper site to this version

**Keep the old site intact. Build a replacement, prove that it serves your
maps, then switch traffic.** If you only have time for one step today,
[run the read-only preflight with an assistant](Migration-preflight.md).
Ask another operator to review the recovery plan and the evidence before cutover.

This guide targets the [HistoryForge Compose stack](../docker-compose.yml)
with Rails 8.1, Ruby 4.1, PostgreSQL 19, PostGIS and a separate
[Python renderer](Architecture.md). You can migrate data without installing
each intermediate Rails version on production. Whether the database can
move directly depends on your fork and migration history. No general
Rails 4.2 restore or automatic legacy mask import is guaranteed.

## 1. Decide whether the source is ready

Pin both revisions. Compare the [preflight results](Migration-preflight.md)
with the [target schema](../db/schema.rb), [migration files](../db/migrate)
and [map model](../app/models/map.rb). Keep a private record of every difference.

| Finding | Decision before proceeding |
| --- | --- |
| The old database includes migration 20190228170210 and the earlier history and schema match | Rehearse the pending migrations on a restored copy. |
| Missing migrations, fork-specific tables, custom login or storage | Review the actual differences. Rehearse any required intermediate upgrade or data conversion separately. Never mark an unapplied migration as run. |
| GML, masked TIFFs or masking states | Plan the separate mask conversion in step 4 before scheduling downtime. |
| Missing originals, unexplained geometry or unreadable images | Record affected IDs and recover from backups. A working published tile cannot prove the source exists. |

Save examples **before** changing anything. Choose a published sheet, a
masked sheet, a draft, a private map, a multi-sheet mosaic and an empty
mosaic where available. Record IDs, memberships, extents, expected visibility,
control points and sample pixels. Save real WMS requests, XYZ tiles and
download URLs used by clients. Keep credentials out of the samples.
Check the [bug ledger](../BUG_LEDGER.md) for known differences such as
stale mosaic indexes and mixed spatial reference IDs.

## 2. Prove recovery on an isolated host

1. Arrange a consistent recovery point. Pause every writer including imports,
   scheduled jobs and administrative scripts. Drain in-flight work. Capture
   a logical PostgreSQL dump, roles and grants, configuration, secrets and
   matching file snapshots before releasing the pause. Keep an independent,
   access-controlled copy and a timestamped checksum manifest.
2. Restore the old release and its data in isolation to prove rollback.
   Record elapsed time and verify sign-in and sample images. A successful
   dump command alone does not establish recoverability.
3. Provision the replacement with a distinct database, storage, credentials
   and private endpoint. Block outbound mail and integrations. Confirm mount
   identities, available space and startup dependencies. Never mount live
   storage writable or connect the new application to the source database.
4. Follow [production setup](Production.md) on the isolated replacement.
   Choose verified GHCR images or build your own. Stop after starting db
   and renderer. **Do not run db:prepare.** Keep the same project name,
   file list and image pins for all commands below. Confirm the effective
   database and mounts again after any shell or configuration change.

Restore into an empty application database. Use dump and restore tools
compatible with the source and target versions. Never attach an old cluster
directory to PostgreSQL 19. Review [database initialization](../docker/init-db.sh)
first. It already creates PostGIS and the application role. Have the database
operator map ownership and privileges, including sequences, and review
extension entries before restoring. For a custom archive, inspect
`pg_restore --list` and use `pg_restore --exit-on-error` with the reviewed
target and role mapping. For plain SQL use `psql -X -v ON_ERROR_STOP=1`.
Stop on any error and investigate before restoring again into a clean target.
Do not run schema loading, seeds or the fresh-install administrator script.

| Preserve from the old site | Target in the supplied web container |
| --- | --- |
| Source TIFFs, including historical filenames | `/app/public/mapimages/src` using each map's `filename` |
| Rectified TIFFs and sidecars | `/app/public/mapimages/dst` using the map ID plus `.tif` for the raster |
| Uploads and thumbnails | `/app/public/uploads` |
| Mosaic shapefile sets | `/app/db/maptileindex` with paths audited after restore |
| Import files, metadata, logs and retained originals | Review `/app/storage`, `/app/db/imports` and `/app/log/imports` against the old configuration |
| GML pairs, masked sources and historical outputs | Keep a separate immutable archive outside the public tree |

Verify checksums, file ownership, counts, IDs, relationships and sequences
against the same recovery point. Check every referenced source and output,
including symlink targets. The renderer needs the same image and index paths
read-only. Stop on any unexplained difference.

## 3. Migrate the restored database

Run each command separately on the **replacement only**. Confirm the
database identity, role, revision and effective mounts before the first write.

```sh
docker compose run --rm --no-deps web bin/rails db:migrate:status
```

Review every pending migration. The [bounds migration](../db/migrate/20261226230000_enforce_wgs84_bounds.rb)
locks tables exclusively and is **irreversible**. It accepts declared SRIDs
0, 4236 or 4326 on maps and 0 or 4326 on layers. It relabels historical WGS84
coordinates without reprojection. Verify actual coordinates against raster
extents first. Stop for genuine alternative projections or unexpected SRIDs.

```sh
docker compose run --rm --no-deps web bin/rails db:migrate
docker compose run --rm --no-deps web bin/rails db:migrate:status
```

Require no unexplained or pending versions. Repeat the preflight queries.
Both bounds columns must declare 4326. NULL bounds can remain. Compare
counts and inspect geographic searches later. A failed migration may leave
earlier migrations committed. Recover from the matched backup if necessary.

## 4. Reconcile masks before opening the editor

The [mask migration](../db/migrate/20261229180000_store_pixel_masks.rb)
adds JSONB storage and a constraint. **It imports no files.** A published
TIFF can render while the editor still cannot use its mask.

- Match each historical file to a map and source dimensions. Separate the
  latest draft from the polygon actually applied. Check unmasked maps too.
- If files exist, have a maintainer review and test a site-specific importer
  against [PixelMask](../app/services/pixel_mask.rb) and the schema constraint.
  Store source pixels measured from the top left. Editor Y runs from the
  bottom. Projected display geometry cannot reconstruct the original draft.
- Run the [outstanding mask and shadow-file checks](Storage-and-repairs.md#upgrading-a-file-backed-installation)
  inside the replacement web environment. Resolve every ID and file. Check
  draft reload and compare inside, edge and outside pixels on a disposable
  re-rectification. Keep the historical output intact.

If the applied shape is unknown or a draft cannot be accounted for, stop.
A zero count of missing applied masks alone does not verify draft recovery.

## 5. Repair derived data in dependency order

Keep writers stopped. Verify destination TIFFs before rebuilding indexes.
Recover missing files first. Re-rectification can change published pixels,
so record the original transform, resampling, control points and mask and
review any regenerated output before accepting it.

Run each task interactively. Answer **n** on the first pass. Review the
selection before repeating with **y**. Replace 12 and 34 with your own
verified rectified map IDs. The overview task requires explicit IDs.

```sh
docker compose run --rm --no-deps web bundle exec rake warper:map_updatebbox
docker compose run --rm --no-deps web bundle exec rake 'warper:repair_overviews[12,34]'
docker compose run --rm --no-deps web bundle exec rake warper:repair_mosaic_indexes
```

The first task selects missing bounds only. Compare existing extents with
GDAL independently. Check overview reads at reduced resolution and verify
full-resolution pixels after repair. The final task includes hidden mosaics
and checks paths, bounds and counts. Repairs can partially persist. Save
results and repeat audits until they succeed with zero candidates.

## 6. Test the replacement privately

Start the matched web, renderer, Redis and proxy services behind restricted access.
Keep automation disabled. Check [feature flags and OAuth](Configuration.md)
against the source. Omitted switches default to enabled. Test the public
hostname and HTTPS through a private routing override before changing DNS.

- [ ] An existing operator can sign in. Roles, restrictions, private data,
  password recovery through a test mailbox and required API clients work.
- [ ] Baseline IDs, memberships, control points, audits, thumbnails, map
  searches and extents agree. Explain any intended changes.
- [ ] Replay saved WMS and XYZ URLs as a visitor. Decode images and compare
  coverage, transparency, landmarks and mosaic seams at multiple zooms.
  Confirm empty mosaics return 204 for imagery. Check an actual downstream viewer.
- [ ] On disposable rehearsal data, [upload, clip, rectify and publish](Rectifying-a-map.md).
  Edit again and verify changed pixels in the map and mosaic. Restart services
  and repeat a real render. A green health check cannot prove file access.
- [ ] Verify backups, restore timing, alert delivery, peak disk and memory
  use. Agree on a maintenance window, abort deadline and rollback owner.

## 7. Cut over once

Freeze old writes and drain jobs again. Capture the **final** matched
recovery point. Restore cleanly and repeat the rehearsed migrations, file
checks, repairs and read-only acceptance tests. Never promote stale
rehearsal data. Keep the old site fenced. Switch traffic with writes still
blocked and verify TLS, old URLs and real imagery externally. Open writes
on the replacement alone after operator and reviewer sign-off. Enable jobs
once. Monitor errors, rendering latency, storage and the first backup.

**Before new writes**, route back to the intact old stack if checks fail.
Verify its database and files match before reopening it. **After new writes**,
freeze both sides and preserve the new database and files together. Reconcile
every intervening edit before switching back or repair the replacement in
place. Rolling back the application image cannot undo the schema or file changes.
