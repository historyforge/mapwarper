# Why HFMaps switched

For a WMS image or XYZ tile, Rails combines the map or mosaic version with
a digest of the request parameters. A hit supplies the image bytes and
content type. On a miss Rails asks MapScript to render and caches the result.
After an edit, a new version selects a new key. The old image can still
occupy space. Browser revalidation is separate from this server-side reuse.

On December 29, 2026, a live HFMaps inventory found **862,272 files** written
since November 18. They occupied 23.37 GiB of disk blocks plus 0.74 GiB for
directories. Even entries matching current map and mosaic versions occupied
17.44 GiB. Deleting obsolete versions alone would leave most of the problem.

An initial replay suggested testing a shared 2 GiB cache. But two crawler
agents accounted for 139,320 of 191,751 successful image requests in the
December 15–29 logs. Excluding those agents to model the new proxy policy
left 52,431 requests. Of 36,899 distinct targets, 32,518 appeared only once.
The estimated hit rate at 2 GiB with first-in, first-out eviction fell from
57.0% to 23.3%. That simulation counted response bytes in one shared cache.
It could neither predict per-worker Rails memory use nor select an optimal
size for a different site.

[The switch to MemoryStore](https://github.com/historyforge/mapwarper/commit/9ba0ed82eb3a241dcdd8ed60409e0e867e461047)
put a budget on retained entries without adding a cache service or a disk
cleanup job. **128 MiB was a starting point.** A later rehearsal on the
replacement host replayed the busiest minute by locality referrals twice
with that setting. All 719 WMS responses matched byte for byte across passes.
Median Rails time fell from 81 to 27 ms and mean host CPU from 29% to 16%.

The first pass used the existing cache. Each pass returned only 10.75 MiB,
and no direct hit counts were available. This showed a benefit consistent
with short-term reuse. It left sustained eviction and the best size for
larger workloads open for measurement.

[Choose and size your own cache](Production-cache.md).
