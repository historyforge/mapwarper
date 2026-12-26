require 'test_helper'
require 'tempfile'
require 'tmpdir'
require 'timeout'

class BackgroundImportTest < ActionDispatch::IntegrationTest
  # Spawnling's fork needs to see committed rows through its own connection.
  self.use_transactional_tests = false

  setup do
    @previous_staging_directory = APP_CONFIG['import_maps_sftp_path']
    @staging_directory = Dir.mktmpdir('mapwarper-import-')
    APP_CONFIG['import_maps_sftp_path'] = @staging_directory
    @admin = create(:admin, login: 'import-worker-test', email: 'import-worker@example.test')
    @role = @admin.roles.find_by!(name: 'administrator')
    @headers = { 'X-User-Id' => @admin.id.to_s, 'X-User-Token' => @admin.authentication_token }
  end

  teardown do
    if @import
      @import.maps.each(&:destroy!)
      @import.layers.clear
      @import.destroy!
    end
    @layer.destroy! if @layer
    if @admin
      @admin.permissions.destroy_all
      @admin.destroy!
    end
    @role.destroy! if @role
  ensure
    APP_CONFIG['import_maps_sftp_path'] = @previous_staging_directory
    FileUtils.remove_entry(@staging_directory) if @staging_directory
  end

  test 'the background worker creates the map and adds it to the selected mosaic' do
    @layer = Layer.create!(name: 'Imported sheets', user: @admin)
    stage_scan
    csv = File.read(Rails.root.join('test/fixtures/data/imports/import_one.csv')).sub('100x70map.png', 'worker-scan.png')
    create_import('Historical scans', csv, layers: [@layer])

    start_import
    wait_for_worker

    assert_equal :finished, @import.status, import_log
    assert_equal 1, @import.imported_count
    assert @import.finished_at.present?
    map = @import.maps.find_by!(unique_id: '12304')
    assert_equal [map.id], @layer.reload.map_ids
    assert_equal 1, @layer.maps_count
    assert_equal @admin.id, map.owner_id
    assert_equal :available, map.status
    assert File.file?(map.unwarped_filename)
    assert_includes import_log, 'Finished import'
  end

  test 'the background worker reports a missing source scan' do
    create_import('Incomplete batch', "uuid,filename,title\nmissing-scan,missing-scan.png,Missing scan\n")

    start_import
    wait_for_worker

    assert_equal :failed, @import.status, import_log
    assert_equal 0, @import.imported_count
    assert_empty @import.maps
    assert_includes import_log, 'missing-scan.png'
  end

  test 'the background worker reports a rejected map row' do
    stage_scan
    create_import('Invalid batch', "uuid,filename,title\ninvalid-row,worker-scan.png,\n")

    start_import
    wait_for_worker

    assert_equal :failed, @import.status, import_log
    assert_equal 0, @import.imported_count
    assert_empty @import.maps
    assert_includes import_log, "Title can't be blank"
  end

  private

  def stage_scan
    FileUtils.cp(Rails.root.join('test/fixtures/data/imports/images/100x70map.png'),
                 File.join(@staging_directory, 'worker-scan.png'))
  end

  def create_import(name, csv, layers: [])
    Tempfile.create(['import-metadata', '.csv']) do |metadata|
      metadata.write(csv)
      metadata.rewind
      @import = Import.create!(name: name, user: @admin, metadata: metadata, layers: layers)
    end
  end

  def start_import
    patch "/api/v1/imports/#{@import.id}/start.json", headers: @headers
    assert_response :success
    assert_equal 'running', JSON.parse(response.body).dig('data', 'attributes', 'status')
  end

  def wait_for_worker
    Timeout.timeout(15) do
      until %i[finished failed].include?(@import.reload.status)
        sleep 0.05
      end
    end
  rescue Timeout::Error
    flunk "Import stayed #{@import.status}. #{import_log}"
  end

  def import_log
    File.file?(@import.log_path) ? File.read(@import.log_path) : 'The worker wrote no import log.'
  end
end
