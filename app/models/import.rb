class Import < ActiveRecord::Base
  require 'csv'
  
  has_many :maps
  belongs_to :layer
  belongs_to :user, :class_name => "User"
  has_and_belongs_to_many :layers

  has_attached_file :metadata,
    path: ":rails_root/db/:class/:attachment/:id_partition/:filename", 
    url:  ":rails_root/db/:class/:attachment/:id_partition/:filename",
    preserve_files: false,
    restricted_characters: /[&$+,\/:;=?@<>\[\]\{\}\)\(\'\"\|\\\^~%# ]/
  
  validates_attachment_content_type :metadata, content_type: ["text/csv", "text/plain"]
  validates_presence_of :metadata, :message => :no_file_uploaded
  
  acts_as_enum :status, [:ready, :running, :finished, :failed]

  after_initialize :default_values
  after_destroy :delete_logfile
  
  def default_values
    self.status ||= :ready
    self.imported_count ||= 0
    self.file_count = dir_file_count
  end
  
  def logfile
    "import-#{id}-#{Time.new.strftime('%Y-%m-%d-%H%M%S')}.log"
  end
  
  def log_path
    "#{Rails.root}/log/imports/#{log_filename}"
  end

  def import_logger
    @import_logger ||= Logger.new(log_path)
  end

  
  def prepare_run
    update!(status: :running, log_filename: logfile)
  end

  def finish_import
    save_maps_to_layers unless save_layer == false
    log_info "Finished import #{Time.current}"
    update!(status: :finished, finished_at: Time.current)
  end

  def import!(options = {})
    prepare_run unless options[:async]
    log_info "Started import #{Time.current}"
    begin
      import_maps
      finish_import
    rescue StandardError => error
      log_error "Error with import #{error.inspect}"
      log_error error.backtrace
      update!(status: :failed, finished_at: nil)
    end
    status
  end

  def import_maps
    map_data = CSV.read(metadata.path, headers: true, header_converters: :symbol, liberal_parsing: true)
    map_data.by_row!
    map_data.each do  | map_row |
      uuid = map_row[:uuid]
      if Map.exists?(unique_id: uuid)
        map = Map.find_by_unique_id(uuid)
        map.import_id = self.id
        log_info "Map already exists. Adding it to the import" + map.inspect
        map.save!
        next
      end
      filename = map_row[:filename]
      raise ArgumentError, "Import row #{uuid.inspect} is missing a source filename" if filename.blank?

      upload_filename = File.join(APP_CONFIG.fetch('import_maps_sftp_path'), filename)
      unless File.file?(upload_filename)
        raise ArgumentError, "Source scan not found for import row #{uuid.inspect}: #{filename}"
      end
     
      published_date = map_row[:published_date]
      issue_year = map_row[:issue_year] 
      date_depicted = map_row[:date_depicted]
      
      # if theres no issue year, convert the year from published date
      unless published_date.blank? && issue_year.blank?
        date = DateTime.parse(published_date)
        issue_year = date.year
      end

      date_depicted = issue_year if date_depicted.blank?
    
      description = map_row[:description]

      #example of using custom fields in csv to build out description
      #unless map_row[:additional_information].blank?
       # description = description +  " Additional Information: " + map_row[:additional_information]
      #end


      tag_list = map_row[:tag_list]
      subject_area = map_row[:subject_area] 
      publisher = map_row[:publisher] 
      authors = map_row[:authors] 
      source_uri = map_row[:source_uri] 
      scale = map_row[:scale]
      published_date =  map_row[:published_date]
      reprint_date = map_row[:reprint_date]
      publication_place = map_row[:publication_place]
      metadata_projection = map_row[:metadata_projection]
      metadata_lat = map_row[:lat]
      metadata_lon = map_row[:lon]
      call_number = map_row[:call_number]

      map = {
        title: map_row[:title],
        description: description,
        date_depicted: date_depicted,
        issue_year: issue_year,
        source_uri: source_uri,
        tag_list: tag_list,
        subject_area: subject_area,
        publisher: publisher,
        authors: authors,
        scale: scale,
        published_date: published_date,
        reprint_date: reprint_date,
        publication_place: publication_place,
        metadata_projection: metadata_projection,
        metadata_lat: metadata_lat,
        metadata_lon: metadata_lon, 
        call_number: call_number,
        unique_id: uuid,
        status: :unloaded,
        map_type: 'is_map',
        public: true
      } 
      map = Map.new(map)
      map.import_id = id
      map.owner = user
      map.users << user

      File.open(upload_filename, 'rb') do |scan|
        map.upload = scan
        map.save!
      end
      log_info "Saved new map #{map.id} from #{filename}"
      Import.increment_counter(:imported_count, id)
    end
  end

  def save_maps_to_layers
    layers.each do |layer|
      layer.maps << (maps.to_a - layer.maps.to_a)
      layer.update_counts
      raise "Could not rebuild mosaic #{layer.id} after import #{id}" unless layer.update_layer
    end
  end

  #counts number of files in the directory 
  def dir_file_count
    directory = APP_CONFIG['import_maps_sftp_path']
    count =  Dir[File.join(directory, '**')].count { |file| File.file?(file) }

    return count
  end
  
  protected

  def update_count
    file_count = dir_file_count
  end
  

  def log_info(msg)
    puts msg  if defined? Rake
    import_logger.info msg
  end
  
  def log_error(msg)
    puts msg  if defined? Rake
    import_logger.error msg
  end
  
  
  def delete_logfile
    if log_filename && log_filename.include?(".log") && File.exists?("#{Rails.root}/log/imports/#{log_filename}")
      File.delete("#{Rails.root}/log/imports/#{log_filename}")
    end
  end

end
