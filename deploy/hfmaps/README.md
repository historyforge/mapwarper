# HFMaps production

Production uses the base docker-compose.yml, the systemd mount requirements
from ../hfmaps-next, and this directory's wrapper, overlay and Caddyfile.
The rehearsal installer overwrites production configuration. Keep it off
the production host.

## Deploy a single image

Run as root on HFMaps. [GitHub Actions](https://github.com/historyforge/mapwarper/actions/workflows/ci.yml)
tests and publishes the web, renderer and database images on successful
pushes to master. Publication never changes the server. Use the commit
SHA of a successful release. For example, to switch Rails alone:

```sh
mapwarper-deploy web f55f41b --check
mapwarper-deploy web f55f41b
mapwarper-compose ps
mapwarper-compose config --images
```

Use a full SHA or at least seven unambiguous hex digits. The tool checks
the master push and publication step, pulls the public GHCR tag, verifies
its source and revision labels, and pins the resolved digest. No GitHub
credential is required. Compare the printed digest to the run summary.
GitHub API rate limits or registry failures stop the release before switching.
The workflow filename and publish step name are part of this check.

`--check` pulls the candidate and validates the merged configuration. For
Rails it runs Active Record's pending migration check in a disposable web
container against the production database. It leaves the pins and running
services alone. Pending migrations require a separate reviewed migration
plan. Review the changes since each service's deployed revision, especially
the Rails–renderer protocol, shared storage and database compatibility.
CI tests a matching set of images. Independently deployed versions must
still work together. Check out and install any required host configuration
separately. An image deployment does not update /srv/mapwarper.

The tool serializes deployments with a host lock. Coordinate other manual
Compose work separately. It saves the old image identity, atomically replaces
the pin file, then runs `up` for only the selected service with dependencies,
building and pulling disabled. Expect a brief interruption and a cold cache
for web. It verifies the image ID, compares all other container IDs, start
times, restart counts and image IDs, and checks a fresh PNG through Caddy.
A failed check returns an error. Inspect the pins, containers and logs
before deciding whether to roll back.

- Use `mapwarper-deploy renderer SHA` for Python, MapScript or renderer image
  changes. Check compatibility with the running Rails process first.
- Use `mapwarper-deploy db SHA` only during a planned database maintenance
  window, after a verified backup and PostGIS compatibility review. The
  tool rejects PostgreSQL major version changes. It never migrates data,
  applies extension upgrades or drops volumes.
- Caddy is managed independently. Keep using the wrapper for all services,
  including backups and restarts. Do not run bare Compose on this host.

### Roll back one service

```sh
mapwarper-deploy rollback web --check
mapwarper-deploy rollback web
```

One previous image per service is recorded in
`/etc/mapwarper/previous-SERVICE.json`. Rollback checks the current pin
and the saved local image ID. It does not contact GitHub. The first
rollback restores the previous local image by removing that service's pin.
Keep those local image tags intact and avoid pruning rollback images.
Rollback cannot undo schema or data changes. Review their compatibility
before proceeding. A failed switch may have already installed the new
pin, which also controls the next systemd start.

### Install on an existing local-build host

Use Python 3, Docker Compose with support for `!reset` (verified on HFMaps
2.40.3), and the existing HFMaps stack and `check-mapwarper` probe.
Run from this directory. The initial empty overlay keeps all local builds
in place. Never reinitialize it on an existing pinned host.

```sh
python3 test_deploy.py
(umask 077; set -C; printf 'services: {}\n' > /etc/mapwarper/images.yml)
install -m 0755 mapwarper-compose mapwarper-deploy /usr/local/sbin/
mapwarper-compose config --quiet
```

For subsequent upgrades install only the two scripts. The wrapper adds
`/etc/mapwarper/images.yml` last, after the base and production files.
Back up this generated file and the rollback records with the host
configuration. Never set `MAPWARPER_IMAGES` in the host environment.
The tool uses it only to preview candidate overlays. Unpinned services
retain their existing build configuration. Keep their local images
available for systemd's `--no-build` startup.

## Password resets and other mail

Set `SMTP_PASSWORD` to the HistoryForge SendGrid API key in the existing
root-owned `/srv/mapwarper/.env` (mode 0600). The production overlay requires
a nonempty key and passes it only to web. Keep it out of the checkout and
use `mapwarper-compose config --quiet` to validate without printing secrets.
After rotation, run `mapwarper-compose up -d --no-deps --no-build --wait web`.
The overlay sets `MAILER_PROTOCOL=https` for public links. Local Docker and the
private rehearsal use HTTP. Install the HFMaps application.yml as described
below to set the sender and reply address. From the checkout on the host,
check the rendered message without sending mail or changing a user account.

```sh
mapwarper-compose exec -T web bundle exec rails runner - < test/production/password_reset_check.rb
```

Check delivery by requesting a reset for an account you control and confirming
that the message arrives with a working HTTPS link.

## Errbit

Before installing the production overlay, create `/etc/mapwarper/errbit.env`
on the host as root with mode 0600. Set `AIRBRAKE_KEY` to the API key from
[HistoryForge MapWarper](https://errors.gorgesapps.us/apps/5b01f7fe20457c00ea4f55ae).
Keep this file outside the checkout. Errbit identifies the application by key.
The numeric project ID supplies the Airbrake client’s required URL segment.

Only the web service reads this file. Recreate web after rotating the key.
Check the Errbit dashboard for a new notice after sending a synthetic exception.
The notifier omits request parameters, headers, session data and full URLs.
Exception messages and backtraces still go to Errbit.

To check the production middleware and notice format locally, run this from
the checkout after creating the web container. It uses a loopback receiver with a
synthetic key and cannot reach the real Errbit service.

```sh
docker run --rm -i --network none -e SECRET_KEY_BASE_DUMMY=1 -e BASE_URL=maps.example.test \
  "$(docker compose images -q web)" bundle exec ruby - < test/production/errbit_check.rb
```

## HFMaps feature settings

Install the site configuration before activating this Compose overlay. Only the web service reads it. The existing Docker account runs as UID and GID 10001. The file keeps public signup closed and groups enabled. Turning off comments hides the UI and disables the routes while retaining existing records. The production overlay sets `api_enabled: false` in the mounted application configuration. This closes the v1 guide, data and authentication routes while preserving WMS and XYZ access.

```sh
install -m 0640 -o root -g 10001 application.yml /etc/mapwarper/application.yml
install -m 0600 compose.yml /etc/mapwarper/compose.yml
mapwarper-compose config --quiet
mapwarper-compose up -d --no-build --no-deps --force-recreate --wait web
```

After a change, verify that /groups and /u/sign_in return 200, and /comments, /maps/14/comments, /layers/374/comments, /u/sign_up, /api/v1 and /api/v1/maps.json return 404. Check /maps/tag.rss?id=long+island and a public WMS render as well.

## Nightly database backup

Install as root from this directory on the provisioned server. Verify the volume identity against the deployment inventory first. The backup runs on the host and requires the running MapWarper stack.

```sh
findmnt /mnt/historyforge_maps_next
install -m 755 backup-mapwarper /usr/local/sbin/
install -m 644 mapwarper-backup.{service,timer} /etc/systemd/system/
systemctl daemon-reload
systemctl start mapwarper-backup.service
./verify-restore /mnt/historyforge_maps_next/backups/mapwarper/$(TZ=America/New_York date +%F)
systemctl enable --now mapwarper-backup.timer
systemctl list-timers mapwarper-backup.timer
```

At midnight in America/New_York the persistent systemd timer starts a custom-format dump. A missed schedule can run at boot. The job checks the database name, six table data entries, full archive readability and SHA-256 before publishing the dated directory. A repeat on the same date checks the existing checksum. Keep the newest 30 successful dates. Inspect the latest result with `systemctl show mapwarper-backup.service -p Result -p ExecMainStatus` and the service journal.

The restore drill runs a disposable PostgreSQL cluster with no network and a 1 GiB temporary filesystem. Compare its counts and geometry samples with the source at capture time. The database archive requires the mapwarper role and PostGIS. Back up roles, secrets, uploads, indexes, imagery and off-site copies separately. The attached volume holds both local dumps and imagery.

## Public proxy

Install compose.yml and Caddyfile into /etc/mapwarper with root ownership and mode 0600. Validate the merged configuration with `mapwarper-compose config --quiet`. Validate the candidate Caddyfile with the deployed Caddy image before replacing the proxy. Recreate only the proxy with `mapwarper-compose up -d --no-deps --no-build proxy`.

Keep public TCP ports 80 and 443 reachable and preserve the Caddy data and config volumes. Caddy manages public certificates in /data and redirects HTTP automatically. The original manual key and certificate are no longer mounted. Never remove the named volumes during an upgrade.

On January 1, 2027, staging issuance used separate ephemeral storage. An HTTP-01 challenge then obtained the production certificate into the persistent data volume while the previous HTTPS listener remained online. The replacement proxy served the same certificate fingerprint. Verify public redirects with a WMS query, HTTPS trust and expiry, /up, real WMS and XYZ pixels, and the crawler exceptions after changes.

## Icinga monitoring

The Director host and agent CN are `maps.historyforge.net`. The parent zone
and endpoint are both `icinga2.gorgesapps.us`. The agent connects outbound on
TCP 5665 and listens on loopback. For a rebuild, install `icinga2-bin` and
`monitoring-plugins-basic`, verify the parent certificate against a trusted
peer, and enroll with the host-specific Director ticket and a fresh local key.
Accept commands and configuration, disable the sample configuration, validate
with `icinga2 daemon -C` and enable icinga2. Keep credentials out of git.

Director checks the HTTP 308 and HTTPS 200 responses and certificate expiry
externally. The HFMaps HTTPS template inherits http and exposes http_sni.
Enable both SSL and SNI with the production virtual host. The host overrides
disk_space thresholds to 20% warning and 15% critical free space because
/boot is smaller than the shared 1024 MiB warning threshold.

Install from this directory as root after the application and backup timer:

```bash
install -m 0755 check-mapwarper /usr/local/sbin/
install -m 0644 mapwarper-check@.service mapwarper-check@.timer /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now mapwarper-check@{backup,render}.timer
systemctl start mapwarper-check@{backup,render}.service
```

Every two minutes each successful check updates a separate root-owned timestamp.
The Director template HFMaps freshness runs file_age on the agent. MapWarper
backup and MapWarper render use file_age_file values `/run/mapwarper-backup.ok`
and `/run/mapwarper-render.ok` respectively. Plugin defaults warn after four
minutes and go critical after ten minutes or immediately on a missing file
at check time. Scheduling and notification retries add latency. Keep nagios
out of the Docker group and the backup directory.

Use `journalctl -u mapwarper-check@backup -u mapwarper-check@render -n 40`
to diagnose failures. Both require the production volume UUID. Backup checks
the timer, service result and latest dump checksum and age (26 hours maximum).
Render checks Compose health and fetches a known nonblank tile from mosaic 374
through local HTTPS. Its unique query changes the Rails cache key. Revisit the
probe if that mosaic is retired or cache keys change. After recovery confirm
both timestamps advance and both services return OK in Icinga.
