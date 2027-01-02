# Why MapScript runs in Python

For years, MapWarper was stuck on Rails 4.2 because it relied on
`ruby-mapscript`, the Ruby bindings for MapServer.

We moved WMS and tile rendering into a separate Python service that uses
MapServer’s Python MapScript bindings. Docker Compose starts and manages
the renderer alongside Rails. This let us upgrade to Rails 8.1 and Ruby 4.1
while keeping the same public map URLs.

Rails still uses GDAL to rectify scans and build mosaic indexes. When a
requested image is missing from the Rails cache, Rails asks the renderer
for it over a private Unix socket. The renderer has read-only access to the
same GeoTIFFs and mosaic indexes as Rails.
