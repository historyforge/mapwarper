ENV['RAILS_ENV'] ||= 'test'
ENV['BASE_URL'] = 'maps.example.test'
require File.expand_path('../../config/environment', __FILE__)
require 'rails/test_help'
require 'webmock/minitest'

# WebMock represents the Excon Unix-socket request as an HTTP URI.
LOCAL_RENDER_REQUEST = ->(uri) { uri.scheme == 'http' && uri.host == 'unix' && uri.path.match?(%r{\A/+render\z}) }
#require "mocha/test_unit"
require 'mocha/minitest'

require 'tmpdir'

test_storage = Dir.mktmpdir('mapwarper-test-')
Object.send(:remove_const, :SRC_MAPS_DIR)
SRC_MAPS_DIR = File.join(test_storage, 'src')
Object.send(:remove_const, :DST_MAPS_DIR)
DST_MAPS_DIR = File.join(test_storage, 'dst')
Object.send(:remove_const, :TILEINDEX_DIR)
TILEINDEX_DIR = File.join(test_storage, 'tileindex')

FileUtils.mkdir_p([SRC_MAPS_DIR, File.join(DST_MAPS_DIR, 'png'), TILEINDEX_DIR])
FileUtils.cp(Dir[Rails.root.join('test/fixtures/data/*.tif')], SRC_MAPS_DIR)
APP_CONFIG['import_maps_sftp_path'] = Rails.root.join('test/fixtures/data/imports/images').to_s
TEST_PUBLIC_DIR = File.join(test_storage, 'public')
Paperclip::Attachment.default_options[:path] = "#{TEST_PUBLIC_DIR}:url"

Minitest.after_run { FileUtils.remove_entry(test_storage) }

class ActiveSupport::TestCase
  include FactoryGirl::Syntax::Methods
  fixtures :all

  Map.auditing_enabled = false
  Gcp.auditing_enabled = false

  def admin_sign_in
    admin_user = FactoryGirl.create(:admin)
    request.env["devise.mapping"] = Devise.mappings[:admin]
    sign_in admin_user
  end
  
  def normal_user_sign_in
    user = FactoryGirl.create(:user)
    request.env["devise.mapping"] = Devise.mappings[:user]
    sign_in user
  end
  
   def editor_user_sign_in
    user = FactoryGirl.create(:editor)
    request.env["devise.mapping"] = Devise.mappings[:editor]
    sign_in user
  end
end

 #from http://stackoverflow.com/questions/4901306/how-can-i-mute-rails-3-deprecation-warnings-selectively
 #we are doing it manually anyhow..
 module ActiveSupport
  class Deprecation
    module Reporting
      # Mute specific deprecation messages
      def warn(message = nil, callstack = nil)
        return if message.match(/Automatic updating of counter caches/)

        super
      end
    end
  end
end
