require 'test_helper'
require 'action_dispatch/system_test_case'
require 'capybara/rails'
require 'selenium-webdriver'
require 'tempfile'

Capybara.app = Rack::Static.new(Rails.application, urls: ['/uploads'], root: TEST_PUBLIC_DIR)

Capybara.register_driver :mapwarper_chrome do |app|
  options = Selenium::WebDriver::Chrome::Options.new
  options.add_argument('--headless')
  options.add_argument('--window-size=1400,1000')
  options.add_argument('--disable-dev-shm-usage')
  options.add_argument('--no-sandbox') if ENV['MAPWARPER_CHROME_NO_SANDBOX'] == '1'
  Capybara::Selenium::Driver.new(app, browser: :chrome, options: options)
end

class PublishGeoreferencedMapTest < ActionDispatch::SystemTestCase
  driven_by :mapwarper_chrome

  setup do
    # The browser driver and the renderer are both real, local test dependencies.
    WebMock.disable_net_connect!(allow_localhost: true, allow: ->(uri) { uri.host == 'unix' && uri.path == '/render' })
    @previous_forgery_protection = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
  end

  teardown do
    ActionController::Base.allow_forgery_protection = @previous_forgery_protection
  end

  def after_teardown
    super
  ensure
    page.driver.quit
    WebMock.disable_net_connect!
  end

  test 'an administrator can rectify a scan and publish tiles for an anonymous overlay' do
    publisher = create(:admin)
    title = 'Ithaca town map'
    visit new_map_path
    assert_current_path new_user_session_path
    fill_in 'user_email', with: publisher.email
    fill_in 'user_password', with: publisher.password
    find('form#new_user input[type=submit]').click

    assert_current_path new_map_path
    fill_in 'map_title', with: title
    attach_file 'map_upload', Rails.root.join('test/fixtures/data/100x70map.png')
    click_button 'Create'

    assert_selector '.maplist_title', text: title
    map = Map.find_by!(title: title)
    assert_equal publisher.id, map.owner_id
    assert_equal :available, map.status
    thumbnail = find("img[src^='/uploads/#{map.id}/thumb/']")
    assert page.evaluate_async_script(<<~JS, thumbnail), 'Uploaded thumbnail could not be loaded'
      const [image, done] = arguments;
      image.decode().then(() => done(image.naturalWidth > 0), () => done(false));
    JS

    visit warp_map_path(map)
    click_link 'controlPointLink'
    upload_control_points
    assert_current_path map_path(map), ignore_query: true

    visit warp_map_path(map)
    click_link 'controlPointLink'
    assert_selector '#gcp_list tr', count: 4
    find('#warp_button').click
    assert_text 'Map rectified.', wait: 20

    assert_equal :warped, map.reload.status
    assert File.file?(map.warped_filename)
    assert map.bbox.present?

    visit map_path(map)
    accept_confirm { click_link 'Publish', exact: true }
    assert_link 'UnPublish', exact: true
    assert_equal :published, map.reload.status

    visit export_map_path(map)
    assert_link 'Download rectified GeoTiff'
    template = find('.export-tab-container').text[%r{/maps/tile/\d+/\{z\}/\{x\}/\{y\}\.png}]
    assert_equal "/maps/tile/#{map.id}/{z}/{x}/{y}.png", template

    # The tile at z=14/x=4710/y=6054 covers the center of the control points.
    assert_anonymous_tile(template.sub('{z}', '14').sub('{x}', '4710').sub('{y}', '6054'))
  end

  private

  def upload_control_points
    Tempfile.create(['ithaca-points', '.csv']) do |file|
      file.write(<<~CSV)
        x,y,lon,lat,name
        10,10,-76.52,42.46,Northwest
        90,10,-76.48,42.46,Northeast
        10,60,-76.52,42.43,Southwest
        90,60,-76.48,42.43,Southeast
      CSV
      file.flush
      attach_file 'file', file.path
      find('#upload-csv-button').click
      assert_current_path(%r{\A/maps/\d+\z}, ignore_query: true)
    end
  end

  def assert_anonymous_tile(path)
    result = page.evaluate_async_script(<<~JS, path)
      const [url, done] = arguments;
      fetch(url, { credentials: 'omit' }).then(async response => {
        if (!response.ok) return done({ httpStatus: response.status });

        const image = await createImageBitmap(await response.blob());
        const canvas = document.createElement('canvas');
        canvas.width = image.width;
        canvas.height = image.height;
        const context = canvas.getContext('2d');
        context.drawImage(image, 0, 0);

        const rgba = context.getImageData(0, 0, image.width, image.height).data;
        const colors = new Set();
        let visiblePixels = 0;
        for (let i = 0; i < rgba.length; i += 4) {
          if (rgba[i + 3] !== 0) {
            visiblePixels++;
            colors.add(rgba[i] + 256 * rgba[i + 1] + 65536 * rgba[i + 2]);
          }
        }
        done({
          httpStatus: response.status,
          type: response.headers.get('content-type'),
          width: image.width,
          height: image.height,
          visiblePixels,
          colors: colors.size
        });
      }).catch(error => done({ fetchError: String(error) }));
    JS

    assert_equal 200, result['httpStatus'], result.inspect
    assert_equal 'image/png', result['type']
    assert_equal [256, 256], result.values_at('width', 'height')
    assert_operator result['visiblePixels'], :>, 1000
    assert_operator result['colors'], :>, 10
  end
end
