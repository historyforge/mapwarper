require 'test_helper'

class ImportTest < ActiveSupport::TestCase
  test 'rows without UUIDs create distinct maps' do
    previous_directory = APP_CONFIG.fetch('import_maps_sftp_path')
    APP_CONFIG['import_maps_sftp_path'] = Rails.root.join('test/fixtures/data').to_s
    unrelated = create(:basic_map, unique_id: nil)
    import = Import.new(name: 'Unnumbered scans', user: create(:admin))
    import.metadata.options[:path] = File.expand_path('../import-metadata/:id/:filename', TEST_PUBLIC_DIR)
    File.open(Rails.root.join('test/fixtures/data/imports/without_uuid.csv')) do |csv|
      import.metadata = csv
      import.save!
    end

    assert_difference('Map.count', 2) do
      assert_equal :finished, import.import!, File.read(import.log_path)
    end
    assert_equal ['First scan', 'Second scan'], import.maps.order(:title).pluck(:title)
    assert_nil unrelated.reload.import_id
    assert_equal 2, import.reload.imported_count
  ensure
    APP_CONFIG['import_maps_sftp_path'] = previous_directory
    FileUtils.rm_f(import.log_path) if import && import.log_filename
  end

  test 'imports a CSV row and its staged scan into an available map' do
    import = Import.new(name: 'Historical scans', user: create(:admin))
    import.metadata.options[:path] = File.expand_path('../import-metadata/:id/:filename', TEST_PUBLIC_DIR)
    File.open(Rails.root.join('test/fixtures/data/imports/import_one.csv')) do |csv|
      import.metadata = csv
      import.save!
    end

    assert_difference('Map.count', 1) do
      assert_equal :finished, import.import!
    end

    import.reload
    assert_equal 1, import.imported_count
    assert import.finished_at.present?
    assert_includes File.read(import.log_path), 'Finished import'

    map = import.maps.find_by!(unique_id: '12304')
    assert_equal "old's Map", map.title
    assert_equal 'Description, with comma', map.description
    assert_equal '1932', map.date_depicted
    assert_equal 'https://example.com/23', map.source_uri
    assert_equal %w[demo maps old], map.tag_list.sort
    assert_equal import.user_id, map.owner_id
    assert_equal :available, map.status
    assert_equal [100, 70], [map.width, map.height]
    assert File.file?(map.unwarped_filename)
  ensure
    FileUtils.rm_f(import.log_path) if import && import.log_filename
  end
end
