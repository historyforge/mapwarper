# HFMaps production

Production uses the base docker-compose.yml, the wrapper and systemd mount requirements from ../hfmaps-next, and this directory’s production overlay and Caddyfile. The rehearsal installer overwrites the production configuration. Keep it off the production host.

## HFMaps feature settings

Install the site configuration before activating this Compose overlay. Only the web service reads it. The existing Docker account runs as UID and GID 10001. The file keeps public signup closed and groups enabled. Turning off comments hides the UI and disables the routes while retaining existing records.

```sh
install -m 0640 -o root -g 10001 application.yml /etc/mapwarper/application.yml
install -m 0600 compose.yml /etc/mapwarper/compose.yml
mapwarper-compose config --quiet
mapwarper-compose up -d --no-build --no-deps --force-recreate --wait web
```

After a change, verify that /groups and /u/sign_in return 200, and /comments, /maps/14/comments, /layers/374/comments and /u/sign_up return 404. Check /maps/tag.rss?id=long+island and a public WMS render as well.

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
