Paperclip.options[:content_type_mappings] = {
   jpeg: %w( application/octet-stream ),
   jpg: %w( application/octet-stream )
}

# The maps API accepts base64 image data URIs.
Paperclip::DataUriAdapter.register
