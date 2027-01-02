# Choosing and sizing the production cache

## Browser caching for map and mosaic images

**Existing layer URLs keep working.** Keep the unversioned URL in GIS projects,
HistoryForge layer records, KML and shared links. A browser can store a public
WMS GetMap image or XYZ tile and send its ETag in `If-None-Match` on reuse.
The server replies with `304 Not Modified` for an unchanged representation
before consulting the Rails cache or Python renderer. This works after a
cache eviction or process restart. The ETag distinguishes request parameters
and edits within the same second.

| Image request | HTTP behavior |
|---|---|
| Public, without `v` | `public, no-cache` requires revalidation before reuse |
| Public, with the current `v` | `public, max-age=31536000, immutable` allows 365 days of reuse |
| Unknown or stale `v` reaching the origin | Returns current imagery with `no-store` |
| Private map, hidden mosaic or mosaic containing a private warped sheet | `no-store` |
| Numeric monitoring probe, capabilities or MapServer XML error | `no-store` |

The version is a cache key, not an archive identifier. A browser that already
has a fresh immutable image can keep displaying it until expiration, even
after a visibility change. Only publish material suitable for that retention.
The headers do not impose access controls. Proxies must keep the full query
string in their keys, including `v`, and respect origin cache directives.

MapWarper uses versioned XYZ for signed-in and anonymous rectified previews,
mosaic pages and mosaic overlays. The editing overlay and original scan use
WMS. Successful rectification and cropping refresh loaded previews with
server-issued versions. A new warp rebuilds the affected mosaic indexes.
Adding or removing sheets also refreshes the corresponding mosaic revision.
Metadata edits can change a revision too. When replacing files outside Rails,
update the affected records and rebuild indexes before serving traffic.
Change the `imagery-v1` namespace in `ImageryCache` if renderer changes require
invalidating existing URLs without a record edit.

### Other viewers

To avoid a network request on every revisit, discover the current revision
when opening a layer. Read the `MapWarper-Image-Version` response header on
a public WMS GetCapabilities request, GetMap image or tile. The header is
available to cross-origin JavaScript on the standard WMS and tile paths.
For example, with a public mosaic ID of 42, inspect the response headers with

```sh
curl -sS -D - -o /dev/null 'https://maps.example.org/mosaics/wms/42?service=WMS&request=GetCapabilities&version=1.1.1'
```

Append the returned opaque value as the lowercase query parameter `v` on
GetMap requests or on `/mosaics/tile/42/{z}/{x}/{y}.png?v=VALUE`. Keep
`version=1.1.1` as the WMS protocol version. Use the mosaic’s own revision
even when only one sheet changed. Refresh the revision after editing or
reopening the layer. Clients without a revision should use the original URL.
A fixed version in a saved link can leave a viewer showing old tiles.

The browser and Rails share no storage budget. Versioned and unversioned
requests for the same image share one Rails entry. Browser hits and early
304 responses bypass the fetch counters. Compare network traffic and bytes
transferred alongside server hit rates.

This design adapts the revalidation and XYZ ideas in
[kirstukas7’s PR 7](https://github.com/kirstukas7/mapwarper/pull/7) and
[PR 8](https://github.com/kirstukas7/mapwarper/pull/8).

## Choosing a Rails cache store

Production uses one store for rendered images and other Rails cache entries
such as the news feed. Original TIFFs, records and mosaic indexes live elsewhere.

| Store | Default budget | Use it when |
|---|---|---|
| Redis (default) | 256 MiB shared | You want warm entries across web deployments or several Puma workers. |
| Memory | 128 MiB per process | You run one Puma process and prefer local reads with no cache service. |
| File | No built-in bound | You manage disk space and inodes and need a shared local directory. |

Compose runs a dedicated Redis instance at `redis://redis:6379/0` on an
internal network with no published port. Only the web service joins that
network in production. Keep it isolated from untrusted clients and durable
data. Redis evicts keys using approximate LRU across all keys. RDB snapshots
and append-only logging are disabled. Replacing or restarting Redis empties
the cache. Rails deployments retain entries when Redis stays up and keys
remain compatible. PNG images are already compressed, so the Rails Redis
adapter skips additional compression.

On startup the production Rack application writes and reads a short-lived
test entry. A failed check stops boot. During a running Redis outage, Rails
logs cache failures and renders on misses. Writes can be dropped. Watch
Redis health, Rails logs and renderer load together. There is no automatic
switch to a different store.

## Is memory caching right for you?

Choose Rails `MemoryStore` if people often revisit the same
tiles or pan back over a mosaic, you have RAM to spare at peak load, and
you can afford to render again after a restart. One Puma process with
several threads is a particularly good fit. All its threads share one cache.

| What you observe | What to try |
| --- | --- |
| Most requests are for different places, zooms or bounding boxes | Start small. More RAM cannot turn a one-time request into a hit. |
| A busy map is fast on immediate repeat but slow again after browsing other maps | Test a larger budget. The useful entries may be getting evicted too soon. |
| Several workers repeatedly render the same images, or restarts are costly | Use Redis to share warm entries. |
| Disk space or inodes are scarce, or nobody manages cache cleanup | Prefer memory. The file store can fill the filesystem. |
| You need one shared cache across hosts | Plan a separately secured network. The supplied Redis service is internal to one Compose project. |

## How much memory should you allocate?

For Redis, budget once per server. Start at 256 MiB if the host has room,
then compare 128 and 256 MiB under the same load. Allow headroom for Redis
overhead, fragmentation and buffers beyond `maxmemory`. Include the database,
Rails, rendering and peak GDAL upload and warping jobs. Check host swap and
container RSS during bursts. A machine with little headroom may need less.

**For MemoryStore, first find the per-process ceiling.** Work within the tightest applicable limit.
For a web container, use its memory limit. For a shared host, also budget
for PostgreSQL, the renderer, GDAL jobs, the OS and other services. Calculate
both limits separately if both apply and use the smaller per-process result.

1. Measure peak memory under realistic concurrency with a small cache.
   Include uploads, warps and large WMS responses. Count the full measured
   peak as already committed for a conservative estimate.
2. Reserve additional headroom for bursts, Ruby allocations and measurement
   uncertainty. Divide the remaining memory by the maximum number of Rails
   processes sharing that limit, including overlapping workers during restarts.
   Threads share a budget. Each worker gets its own copy.
3. Treat this result as a ceiling for experiments. Rails estimates entry
   sizes and prunes least recently used entries as the cache fills. The
   setting does not cap process memory. If there's no headroom, address
   capacity first.

For example, a 1,024 MiB web container with a measured 600 MiB peak across
two workers and 168 MiB reserved leaves 256 MiB. With two workers and no
overlap, that gives **128 MiB per worker**. Try 64 and 128 MiB. With four
workers, remeasure the baseline before dividing by four.

**Then find the smallest useful size.** On a rehearsal deployment with the
same worker count and routing, replay a representative busy period at each
candidate size. Include ordinary browsing, repeat visits after other maps
have been viewed, and the crawlers your site allows. Keep request order,
timing and concurrency comparable. Start each trial with empty caches,
then repeat without restarting.

- Compare p95 response time and renderer CPU for WMS and XYZ separately.
  Use the [optional metrics](#measure-cache-reuse) to count hits and misses by route. An HTTP 200
  alone tells you nothing about reuse. Separate automated and human traffic
  where possible.
- Watch peak memory, swap activity and worker restarts. With Compose,
  `docker stats` shows live container usage. Sample throughout the run.
- Keep the smaller setting if the larger one makes little difference to
  users or rendering cost. If a larger cache helps and memory permits,
  double again and retest. Revisit after changes to traffic or worker count.

## Configure and verify

Set these in the Compose project’s `.env` file. Choose one
configuration. Omitting both variables selects Redis at 256 MiB. Compose
applies the Redis limit. Recreating Redis to resize it discards entries.

```dotenv
MAPWARPER_CACHE_STORE=redis
MAPWARPER_CACHE_SIZE_MIB=256
```

Outside Compose, set `MAPWARPER_REDIS_URL` in the Rails environment to the
dedicated server URL. Set the memory limit, eviction policy and persistence
on that Redis server directly. A Rails variable alone cannot resize Redis.

For per-process memory, choose a budget for each worker.

```dotenv
MAPWARPER_CACHE_STORE=memory
MAPWARPER_CACHE_SIZE_MIB=64
```

For the file store, remove the size variable entirely, including any empty
assignment, and set just this line.

```dotenv
MAPWARPER_CACHE_STORE=file
```

Unknown or empty store names, invalid sizes and a memory budget paired with
the file store fail at startup. Memory sizes must be positive whole MiB.

With an installed image, recreate the web service when changing settings.
Use your deployment's Compose wrapper if applicable.

```sh
docker compose up -d --no-build --force-recreate --wait web
docker compose exec web bundle exec rails runner 'puts Rails.cache.class.name'
```

Expect `ActiveSupport::Cache::RedisCacheStore`, `ActiveSupport::Cache::MemoryStore`
or `ActiveSupport::Cache::FileStore`.
The runner starts a separate process and cannot report a Puma worker's
memory cache contents. To return to defaults, remove both settings and
recreate the service.

A normal Compose startup also starts Redis when another store is selected.
For a minimal local installation using memory or files, explicitly select
the store in `.env`, start the database and renderer first, then run each
remaining service without its Compose dependencies. Prepare a new database
as described in [Installation](Installation.md) before starting the web app.

```sh
docker compose up -d --wait db renderer
docker compose up -d --no-deps --wait web
docker compose up -d --no-deps --wait proxy
```

File entries live under `tmp/cache/mapwarper`. Processes using that same
directory can reuse them across process restarts. Standard Compose keeps
them in the container's writable layer, so replacing the container discards
them. Monitor disk space and inodes, set a filesystem quota where practical,
and plan regular clearing before space runs out. Version changes alone
will never reclaim the space. Stop all writers before clearing only the
dedicated cache directory. Older installations used `tmp/cache/rails`.
Neither choice reads that directory. Retire it only after old processes stop.

## Measure cache reuse

For Redis, compare changes in the following counters across busy periods.

```sh
docker compose exec redis redis-cli INFO memory
docker compose exec redis redis-cli INFO stats
docker compose exec redis redis-cli CONFIG GET maxmemory maxmemory-policy save appendonly
```

Check `used_memory`, `used_memory_rss`, `evicted_keys`, `keyspace_hits` and
`keyspace_misses`. Redis counts all keys including probes and other Rails
requests. Rails pruning events apply only to MemoryStore. Counters reset
when Redis restarts. Use route-level Rails reports for image hit rates.

Set `MAPWARPER_CACHE_METRICS=true` in production and recreate the web service.
Omit it or set it to `false` to turn reporting off. Other values prevent
startup. Changing this
flag leaves the selected store and size alone, though restarting a worker
empties its memory cache.

Each Rails process starts reporting on its first instrumented fetch or
memory prune. Every five minutes it logs one `render_cache_metrics` JSON
summary at info level, including idle periods. The counters reset after
each interval. A restart loses the unfinished interval. No request URLs,
cache keys or client identifiers appear in these summaries.

Inspect recent reports with the same Compose project and files.

```sh
docker compose logs --since 24h --no-color web | grep 'render_cache_metrics '
```

- `since` is the UTC start of the interval and `pid` identifies the process.
  Sum counts across workers and intervals before computing a percentage.
- `routes.wms` and `routes.xyz` count map and mosaic image fetches. A tile
  with just a numeric `monitor` query parameter goes into `routes.probe`
  so the deliberately uncached Icinga check cannot skew either hit rate.
  Probe entries still consume cache space. News, requests rejected before
  lookup and requests served entirely by browsers are outside these counts.
- Calculate **hit rate** as `100 × hits / (hits + misses)`. A miss here
  means the render block completed successfully. Failed attempts appear
  separately in `render_errors`. With no successful fetches there is no rate.
  Divide total `render_ms` by total misses for mean generation time when
  misses occurred. This includes the renderer round trip.
- `prunes` counts MemoryStore pruning passes across the process, including
  pressure from other keys. `max_before_prune_bytes` is the largest Rails
  size estimate at the start of a pass. Zero means no pass was observed.
  Neither field measures current occupancy or individual evictions. FileStore
  does not emit these pruning events.
- Where Linux exposes cgroup v2 `memory.current`, `cgroup_bytes` samples
  the whole cgroup at reporting time. Workers in one web container share
  that measurement. Never sum their samples. Check peaks separately.

For a baseline, collect a week at your starting size. Check log rotation
and retain the summary lines separately if necessary. Compare representative
busy windows, excluding warm-up after restarts. If the cache seldom prunes,
try a smaller budget in rehearsal before allocating more. If it prunes often and
repeat views still trigger expensive renders, compare 128 and 256 MiB on
the same trace within the memory ceiling. Frequent pruning by itself can
also mean many one-off requests. Keep the smallest size that meets your
latency and renderer CPU goals.

See [Why HFMaps switched](HFMaps-cache-study.md) for the earlier file and memory cache measurements.
