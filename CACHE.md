# Production cache

Production defaults to a shared 256 MiB Redis cache. Per-process Rails memory and local file storage remain available.

[Choose, size and measure the production cache](docs/Production-cache.md)
or read [why HFMaps switched to memory caching](docs/HFMaps-cache-study.md).

[Browser caching for map and mosaic images](docs/Production-cache.md#browser-caching-for-map-and-mosaic-images)
explains versioned URLs, existing WMS and XYZ links, and how a viewer can discover the current revision.
