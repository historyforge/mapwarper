# HTTP validators and Rails render keys must change together. A URL revision
# selects a caching policy, never a different raster or a separate Rails entry.
module ImageryCache
  extend ActiveSupport::Concern

  included do
    helper_method :imagery_version, :tile_source
  end

  private

  def imagery_version(resource)
    Digest::SHA256.hexdigest("imagery-v1/#{resource.cache_key_with_version}")[0, 24]
  end

  def tile_source(resource)
    path = resource.is_a?(Map) ? tile_map_base_path(resource, locale: nil) : tile_layer_base_path(resource, locale: nil)
    { path: "#{path}/", version: imagery_version(resource) }
  end

  def serve_imagery(resource, operation, shareable:)
    revision = imagery_version(resource)
    key = "wms/#{revision}/#{Digest::SHA256.hexdigest(params.except(:v).to_s)}"
    requested = request.query_parameters['v']
    route = render_cache_route
    discoverable = shareable && route != :probe
    public_image = discoverable && operation.casecmp?('GetMap') && (requested.nil? || requested == revision)

    # Only successful images issue this validator. Revalidate before even
    # reading the cache, which may have been evicted since the last visit.
    if public_image && request.if_none_match.present?
      response.weak_etag = key
      if request.fresh?(response)
        image_cache_headers(requested, revision)
        return head :not_modified
      end
      response.headers.delete('ETag')
    end

    data, type = Rails.cache.fetch(key, mapwarper_route: route) do
      result = yield
      # MapServer can report an exception as a successful XML response.
      unless result.content_type.start_with?('image/')
        if discoverable && operation.casecmp?('GetCapabilities')
          response.headers['MapWarper-Image-Version'] = revision
        end
        no_store
        return send_data result.body, type: result.content_type, disposition: 'inline'
      end
      [result.body, result.content_type]
    end

    if public_image
      response.weak_etag = key
      image_cache_headers(requested, revision)
    else
      no_store
    end
    send_data data, type: type, disposition: 'inline'
  end

  def image_cache_headers(requested, revision)
    response.headers['MapWarper-Image-Version'] = revision
    request.session_options[:skip] = true
    if requested
      expires_in 365.days, public: true, immutable: true
    else
      response.headers['Cache-Control'] = 'public, no-cache'
    end
  end
end
