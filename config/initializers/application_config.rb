CONFIG_PATH="#{Rails.root}/config/application.yml"

APP_CONFIG = YAML.safe_load_file(CONFIG_PATH, aliases: true).fetch(Rails.env)

module Features
  def self.public_signup?
    APP_CONFIG.fetch('public_signup_enabled', true)
  end

  def self.groups?
    APP_CONFIG.fetch('groups_enabled', true)
  end

  def self.comments?
    APP_CONFIG.fetch('comments_enabled', true)
  end

  def self.api?
    APP_CONFIG.fetch('api_enabled', true)
  end

  %w[public_signup_enabled groups_enabled comments_enabled api_enabled].each do |key|
    unless [true, false].include?(APP_CONFIG.fetch(key, true))
      raise ArgumentError, "#{key} in #{CONFIG_PATH} must be a YAML boolean"
    end
  end
end

#directories for maps and layer/mosaic tileindex shapefiles
DST_MAPS_DIR = APP_CONFIG['dst_maps_dir'].blank? ? File.join(Rails.root, '/public/mapimages/dst/') : APP_CONFIG['dst_maps_dir']
SRC_MAPS_DIR = APP_CONFIG['src_maps_dir'].blank? ? File.join(Rails.root, '/public/mapimages/src/') : APP_CONFIG['src_maps_dir']
TILEINDEX_DIR = APP_CONFIG['tileindex_dir'].blank? ? File.join(Rails.root, '/db/maptileindex') : APP_CONFIG['tileindex_dir']

ENV["HCAPTCHA_SITE_KEY"] = APP_CONFIG['hcaptcha_key'].blank?  ?  nil : APP_CONFIG['hcaptcha_key']
ENV["HCAPTCHA_SECRET_KEY"] = APP_CONFIG['hcaptcha_secret'].blank?  ?  nil : APP_CONFIG['hcaptcha_secret']

#if gdal is not on the normal path
GDAL_PATH = APP_CONFIG['gdal_path'] || ""

#
# Uncomment and populate the config file if you want to enable:
# MAX_DIMENSION = will reduce the dimensions of the image when uploaded
# MAX_ATTACHMENT_SIZE = will reject files that are bigger than this
# APP_CONFIG['gdal_memory_limit'] = limit the amount of memory available to gdal
#
#MAX_DIMENSION = APP_CONFIG['max_dimension']
#MAX_ATTACHMENT_SIZE = APP_CONFIG['max_attachment_size']
#GDAL_MEMORY_LIMIT = APP_CONFIG['gdal_memory_limit']

Rails.application.routes.default_url_options[:host] = ENV['BASE_URL']
# ActionMailer::Base.default_url_options[:host] = APP_CONFIG['host']
# ActionMailer::Base.delivery_method = :sendmail
Devise.mailer_sender = APP_CONFIG['email']
