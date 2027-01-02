# MapWarper

MapWarper is an open source application for **geo-rectifying historical maps**.
It lets you line up a scanned map with a modern basemap so you can compare
the same place across time.

The original [MapWarper](https://mapwarper.net/) is based on
[timwaters/mapwarper](https://github.com/timwaters/mapwarper).
This modern version runs at [HistoryForge Maps](https://maps.historyforge.net)
and stays faithful to the original map editing and rectification workflow.

**Moving from Rails 4.2?** Start with the [migration guide](docs/Migrating-from-Rails-4-2.md)
and its [AI-assisted preflight](docs/Migration-preflight.md). Rehearse on a
separate host before changing the live database or imagery.

Browse the **[MapWarper wiki](https://github.com/historyforge/mapwarper/wiki)**
or read the [handbook for this checkout](docs/Home.md).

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

## Try it locally

For a **new, empty installation** with Docker Compose v2 and OpenSSL, run
these commands from the checkout. Keep the generated secrets and named
volumes. The local proxy is for loopback access only.

```sh
bin/compose-init
docker compose build
docker compose up -d --wait db renderer redis
docker compose run --rm --no-deps web bundle exec rails db:prepare
docker compose up -d --wait
```

Open [MapWarper](http://localhost:8080). Signup is closed by default in
this stack. Follow the [installation guide](docs/Installation.md) to create
an administrator, check TLS and verify rendering.

## Documentation

- [Rectify and publish a map](docs/Rectifying-a-map.md)
- [Production deployment with GHCR or your own builds](docs/Production.md)
- [Configuration and OAuth](docs/Configuration.md) · [Renderer architecture](docs/Architecture.md)
- [Production cache](docs/Production-cache.md) · [Map storage, masks and mosaic repairs](docs/Storage-and-repairs.md)
- [Running the tests](docs/Testing.md) · [Bug ledger](BUG_LEDGER.md) · [API v1](README_API.md)
