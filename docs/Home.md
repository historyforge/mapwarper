# MapWarper handbook

**Already running MapWarper on Rails 4.2?** Read [Moving from Rails 4.2](Migrating-from-Rails-4-2.md)
first. Bring the [preflight and handoff template](Migration-preflight.md)
to your operator and AI assistant. The first session is read-only.

## I want to work with maps

- [Rectify a scan, clip the margin, publish a mosaic and test the result](Rectifying-a-map.md)
- [API v1 reference](../README_API.md) covers search, editing and CSV imports. A mosaic is a layer in the API. HistoryForge Maps disables the API but serves WMS and XYZ.

## I run a site

- [Start a fresh local installation](Installation.md) and [configure features and sign-in](Configuration.md)
- [Deploy prebuilt GHCR images or build for production](Production.md)
- [Rehearse recovery](Production.md#prove-a-backup-can-bring-the-site-back) and [diagnose a failed rehearsal](Production.md#diagnose-a-failed-rehearsal)
- [Manage imagery, masks and mosaic indexes](Storage-and-repairs.md)
- [Choose and measure a cache](Production-cache.md) and [see the HFMaps measurements](HFMaps-cache-study.md)

## I work on MapWarper

- [Bug ledger](../BUG_LEDGER.md) lists defects, fixes, regression checks and commits.
- [How Rails, GDAL and Python MapScript work together](Architecture.md)
- [Run the Rails and browser suites](Testing.md)

Edit the Markdown under `docs/` in the [MapWarper repository](https://github.com/historyforge/mapwarper).
Wiki pages are published from master. Use the files at your chosen commit for release-specific instructions.
