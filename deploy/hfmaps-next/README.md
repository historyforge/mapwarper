# HFMaps private rehearsal

This is the installation record for `hfmaps-next`. The initial application revision was `f071bd1cde8e37c92aee50eaf2d4bd762dfc4513` on Ubuntu 26.04.1 LTS, x86-64, two vCPUs, 2 GiB RAM, 4 GiB swap and a 90 GiB root disk. The attached 120 GiB ext4 volume supplies the TIFFs. Leave the live HFMaps droplet and DNS alone during rehearsal.

## Initial verification

The original PostgreSQL 17.12 installation contained the schema, seeded roles and only smoke-test audit history. The PostgreSQL 19 rehearsal uses a new `mapwarper_postgres19` volume. The original `mapwarper_postgres` volume and `mapwarper-db:pg17-rehearsal` image remain on the host for rollback. Starting with PostgreSQL 18, the [official Docker image](https://github.com/docker-library/docs/blob/master/postgres/README.md#pgdata) expects the mount at `/var/lib/postgresql` instead of `/var/lib/postgresql/data`.

The smoke test returned RGBA [200, 100, 50, 255] at the center and [0, 0, 0, 0] outside the mask. Both crawler probes returned HTTP 403. After a systemd service restart, the home page, sign-in page, stylesheet, health endpoint and local TLS check passed. The database had no users, maps or control points and the TIFF directories contained no files. The unit is enabled at boot. A full host reboot and load test remain unverified.

## PostgreSQL 19 verification

The droplet runs PostgreSQL 19.0 with PostGIS 3.7.1. Rails connected as `mapwarper`. We repeated the masked WMS test, then recreated the database container and confirmed that the cluster ID, schema version, role count and audit count were unchanged. The data directory is `/var/lib/postgresql/19/docker`. The home page, sign-in page and health check responded over the SSH tunnel after recreation.

The [isolated Docker test stack](../../README.md#running-the-rails-tests) on the Mac also used PostgreSQL 19.0 and PostGIS 3.7.1. The Rails suite passed 215 tests with 1,983 assertions, and Chromium passed seven tests with 181 assertions. Neither suite had failures, errors or skips. These checks cover a new database. A restore of historical production data remains a separate test.

## Database upgrade and rollback

For the empty rehearsal, the only existing rows were schema metadata, five seeded roles and sixteen audit entries for the earlier synthetic test. We kept that cluster offline. No application data was migrated. A populated installation requires a verified backup and restore plan.

The change used the following sequence on the host after copying the two new files to `/root/hfmaps-next`. These commands describe the one-time transition from version 17. Skip them on a new installation. Keep the application stopped between the switch and database preparation.

```sh
cd /srv/mapwarper
docker tag "$(docker inspect -f '{{.Image}}' mapwarper-db-1)" mapwarper-db:pg17-rehearsal
docker build --target db -f /root/hfmaps-next/Dockerfile -t mapwarper-db:pg19-rehearsal .
systemctl stop mapwarper
install -m 0644 /root/hfmaps-next/Dockerfile /root/hfmaps-next/docker-compose.yml .
docker tag mapwarper-db:pg19-rehearsal mapwarper-db:latest
mapwarper-compose config --quiet
mapwarper-compose up -d --no-build --wait db renderer
mapwarper-compose run --rm -T --no-deps web bundle exec rails db:prepare
systemctl start mapwarper
```

To roll back **before any real data is written**, first check that `docker volume inspect mapwarper_postgres` and `docker image inspect mapwarper-db:pg17-rehearsal` succeed. Stop the service, restore the original `Dockerfile` and `docker-compose.yml` from commit `f071bd1`, retag `mapwarper-db:pg17-rehearsal` as `mapwarper-db:latest`, then start the service and verify the database version and mount. Neither volume contains changes made to the other. Avoid volume pruning while keeping the rollback cluster.

## Connect from the Mac

The initial setup opened a background SSH tunnel. Visit [the rehearsal](http://localhost:18080). The Mac's existing MapWarper on port 8080 stays separate. The tunnel lasts until SSH exits. Check it and close it when finished with these commands.

```sh
ssh -S "$HOME/.ssh/hfmaps-next-18080.sock" -O check hfmaps-next
ssh -S "$HOME/.ssh/hfmaps-next-18080.sock" -O exit hfmaps-next
```

To reconnect after it closes, use this command on the Mac.

```sh
ssh -fNT -M -S "$HOME/.ssh/hfmaps-next-18080.sock" -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -L 127.0.0.1:18080:127.0.0.1:8080 hfmaps-next
curl -fsS http://localhost:18080/up
```

Only Caddy publishes ports on the server, on loopback at 8080 and 8443. Rails generates links for localhost:18080. SSH encrypts the connection to the server. Public registration is closed. SMTP, social login, production TLS and production data are outside this setup. The proxy rejects Meta-ExternalAgent and Meta-WebIndexer. Its HTTPS listener uses Caddy's local CA.

## Provision a fresh host

Run host commands as root. These steps assume a new host, empty storage and a dedicated Docker installation. Never reinitialize an existing volume or replace a populated installation's secrets.

1. Attach the DigitalOcean volume using the name `historyforge-maps-next`. For this installation DigitalOcean formatted the new volume as ext4 and enabled the mount unit by UUID. Check the actual device, filesystem and boot configuration. A directory alone is insufficient.

```sh
lsblk -f
findmnt --mountpoint /mnt/historyforge_maps_next
systemctl is-enabled mnt-historyforge_maps_next.mount
df -hT / /mnt/historyforge_maps_next
swapon --show
```

2. On a fresh droplet with no swap, allocate a single 4 GiB swap file on the root disk. Run this block once.

```sh
set -eu
test ! -e /swapfile
test -z "$(swapon --noheadings --show)"
if grep -q '^/swapfile[[:space:]]' /etc/fstab; then exit 1; fi
install -m 600 /dev/null /swapfile
fallocate -l 4G /swapfile
mkswap /swapfile
swapon /swapfile
echo '/swapfile none swap sw 0 0' >> /etc/fstab
swapon --show
```

3. Install Ubuntu's Docker packages and clone the app. The original host used Docker Compose 2.40.3. Generate credentials **only on first install**, before PostgreSQL creates its data directory. Keep a private backup of `/srv/mapwarper/.env` with the database backup. It contains both database passwords and the Rails secret.

```sh
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends docker.io docker-compose-v2 docker-buildx git openssl curl rsync
systemctl enable --now docker
docker compose version
git clone --branch master --single-branch https://github.com/historyforge/mapwarper.git /srv/mapwarper
cd /srv/mapwarper
git checkout --detach f071bd1cde8e37c92aee50eaf2d4bd762dfc4513
bin/compose-init
stat -c '%a %n' .env
```

4. From the current MapWarper checkout on the Mac, copy the deployment files and the PostgreSQL 19 build and Compose definitions. The pinned commit above predates these changes. Confirm the version and volume layout before building.

```sh
scp -rp deploy/hfmaps-next hfmaps-next:/root/
scp Dockerfile docker-compose.yml hfmaps-next:/root/hfmaps-next/
```

5. Back on the droplet, install the [override](compose.yml), [Caddyfile](Caddyfile), [Compose wrapper](mapwarper-compose) and [systemd unit](mapwarper.service). The [installer](install) creates the required directories with container UID and GID 10001. It neither formats disks nor starts the application. Always use the wrapper for operations. Bare `docker compose up` would use the local project's default volumes and port settings.

```sh
cd /srv/mapwarper
install -m 0644 /root/hfmaps-next/Dockerfile /root/hfmaps-next/docker-compose.yml .
grep 'FROM postgres:19-trixie' Dockerfile
grep 'postgres19:/var/lib/postgresql' docker-compose.yml
/root/hfmaps-next/install
mapwarper-compose pull proxy
mapwarper-compose run --rm -T --no-deps proxy caddy validate --config /etc/caddy/Caddyfile
COMPOSE_PARALLEL_LIMIT=1 mapwarper-compose build
mapwarper-compose up -d --no-build --wait db renderer
mapwarper-compose run --rm -T --no-deps web bundle exec rails db:prepare
systemctl enable --now mapwarper.service
```

The first build compiles native gems and precompiles assets. For a build that survives disconnects, replace the build line with the following command and wait for a successful exit before starting the stack.

```sh
systemd-run --unit=mapwarper-build --working-directory=/srv/mapwarper --setenv=COMPOSE_PARALLEL_LIMIT=1 /usr/local/sbin/mapwarper-compose build
journalctl -fu mapwarper-build
```

## Verify and operate

```sh
systemctl is-enabled mapwarper.service
mapwarper-compose ps
curl -fsS -H 'Host: localhost:18080' http://127.0.0.1:8080/up
curl -fsS -H 'Host: localhost:18080' http://127.0.0.1:8080/ -o /dev/null
mapwarper-compose cp proxy:/data/caddy/pki/authorities/local/root.crt /etc/mapwarper/local-ca.crt
curl -fsS --cacert /etc/mapwarper/local-ca.crt https://localhost:8443/up
for agent in Meta-ExternalAgent Meta-WebIndexer; do
  curl -sS -A "$agent/1.1" -o /dev/null -w "$agent %{http_code}\n" http://127.0.0.1:8080/up
done
mapwarper-compose exec -T db psql -U postgres -d mapwarper -c 'SELECT version(), postgis_full_version(); SHOW data_directory;'
mapwarper-compose exec -T web sh -ec 'test -w /app/public/mapimages/src && test -w /app/public/mapimages/dst'
mapwarper-compose exec -T renderer sh -ec 'test -r /app/public/mapimages/src && test ! -w /app/public/mapimages/src'
```

Before adding users or maps, run the [smoke test](smoke.rb). It creates one synthetic map, verifies its masked WMS response through Caddy and removes the probe map. It refuses a populated installation. A successful health probe alone cannot verify rendering.

```sh
mapwarper-compose exec -T web bundle exec rails runner - < /root/hfmaps-next/smoke.rb
```

If you need a standalone administrator before any data restore, `mapwarper-compose exec web bundle exec rails runner docker/create-admin.rb` prompts for credentials. Plan to replace the rehearsal database when bringing in production data. Do not merge generated users into it.

Use `mapwarper-compose logs --tail 100 web renderer proxy` and `journalctl -u mapwarper.service` for diagnosis. Docker rotates local container logs. The systemd service starts the stack at boot after Docker and the mount, and waits for health during startup. Use `systemctl stop mapwarper` and `systemctl start mapwarper` to stop and start. The unit remains active after startup, so check `mapwarper-compose ps` for current container health. A restart does not rebuild application images.

## Storage and cutover

- The web container writes to `/mnt/historyforge_maps_next/mapimages/{src,dst}`. The renderer reads the same tree at `/app/public/mapimages`. Both services share the renderer socket and mosaic indexes. The Compose bind mount disallows automatic host directory creation.
- The root disk holds the checkout, credentials and Docker volumes including PostgreSQL, uploads, indexes, failed uploads, import files and Caddy state. Keep database and file backups together. Never use `down -v` here. A droplet snapshot alone does not include the attached TIFF volume.
- The web process has a 128 MiB cache shared by its Puma threads. The renderer starts two workers. Check `free -h`, `swapon --show`, `docker stats --no-stream` and both filesystems during load testing.
- Before importing historical data, plan a consistent database and filesystem restore. Preserve original and rectified TIFFs. Reconcile legacy masks separately using the [mask upgrade checks](../../README.md#upgrading-a-file-backed-installation). Keep the original volume intact. Rebuild mosaic indexes for the container paths and verify actual map and mosaic requests.
- A future production cutover requires the public hostname, HTTPS, TLS and application settings, tested backups, and an explicit change to the loopback port bindings. Check the volume UUID and systemd unit after any move. The original 50 GiB droplet disk cannot directly take a snapshot of this 90 GiB disk.
