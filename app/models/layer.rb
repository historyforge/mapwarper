class Layer < ActiveRecord::Base
  has_many :layers_maps, :dependent => :destroy
  has_many :maps,:through => :layers_maps
  belongs_to :user
  
  has_many :comments, as: :commentable, dependent: :destroy
  
  include PgSearch::Model
  multisearchable :against => [:name, :description]
  
  validates_presence_of :name
  validates_length_of :depicts_year, :maximum => 4,:allow_nil => true, :allow_blank => true
  validates_numericality_of :depicts_year, :if => Proc.new {|c| not c.depicts_year.blank?}
  
  scope :with_year, -> { where(:depicts_year =>  'is not null').order(:maps_count) }
  scope :visible, -> {where(:is_visible => true).order(:id)}
  scope :with_maps, -> {where('rectified_maps_count >= 1').order(:rectified_maps_count)}
  

  after_create :update_layer
  after_destroy :delete_tileindex

  def tileindex_filename;   self.id.to_s + '.shp' ; end
  
  def tileindex_dir
    defined?(TILEINDEX_DIR) ? TILEINDEX_DIR : File.join(Rails.root, '/db/maptileindex')
  end

  def tileindex_path;  File.join(tileindex_dir, tileindex_filename) ;  end
  
  def thumb
    if self.maps.first.nil?
      'missing.png'
    elsif !self.maps.first.public?
      'private.png'
    else
      self.maps.first.upload.url(:thumb)
    end
  end
  
  def update_layer
    if maps.warped.empty?
      delete_tileindex
      update!(bbox: nil, bbox_geom: nil)
    else
      return false unless create_tileindex

      set_bounds
    end
    touch
  end

  def update_counts
    update_attribute(:maps_count, self.maps.real_maps.length)
    update_attribute(:rectified_maps_count, self.maps.warped.count)
  end

  #def rectified_maps_count
  #  self.maps.warped.count 
  #end


  def rectified_percent
    percent = ((self.rectified_maps_count.to_f / self.maps_count.to_f) * 100).to_f
    percent.nan? ? 0 : percent
  end

  def publish
    #empty method for publish action of layer
  end

  def merge(destination_layer_id)
    dest_layer = Layer.find(destination_layer_id)
    logger.info "layer #{self.id} merge to #{dest_layer.id.to_s}"

    self.layers_maps.each do | map_layer|
      map_layer.layer = dest_layer
      map_layer.save
    end

    self.update_counts
    dest_layer.update_counts
    self.reload #possibly not needed
    dest_layer.reload #possibly not needed
    dest_layer.update_layer
    
    return true
  end

  #removes map from a layer
  def remove_map(map_id)
    logger.info "layer #{self.id} will have map #{map_id} removed from it"
    map_layer = LayersMap.where(["map_id = ? and layer_id = ?", map_id, self.id]).first
    logger.info "this relationship to be deleted"
    logger.info map_layer.inspect
    map_layer.destroy
    update_counts
    update_layer

  end

  # gdaltindex [-tileindex field_name] [-write_absolute_path] [-skip_different_projection] index_file [gdal_file]*
  def create_tileindex(custom_path=nil)
    tileindex = custom_path || tileindex_path
    filenames = maps.warped.map(&:warped_filename)
    return false if filenames.empty?

    delete_tileindex(tileindex)
    stdout, stderr, status = Open3.capture3("gdaltindex", "-write_absolute_path", tileindex, *filenames)
    unless status.success? && File.file?(tileindex)
      logger.error "gdaltindex failed for mosaic #{id} (#{status}): #{stderr} #{stdout}"
      return false
    end
    true
  end

  def get_bounds
    if self.bbox.blank?
      create_tileindex
      set_bounds
    else
      self.bbox
    end
  end

  #sets bbox
  def set_bounds(custom_path=nil)
    logger.debug "set_bounds in layer"
    tileindex = custom_path || tileindex_path
    unless self.maps.warped.empty?
      command = "ogrinfo #{tileindex} -al -so -ro"
      logger.info command
      #stdin, stdout, stderr = Open3::popen3(command)
      stdout, stderr = Open3.capture3( command )
      sout = stdout
      serr = stderr
      if !serr.blank? 
        logger.error "Error set bounds with layer get extent "+ serr
      else
        extent = sout.scan(/^\w+: \(([0-9\-.]+), ([0-9\-.]+)\) \- \(([0-9\-.]+), ([0-9\-.]+)\)$/).flatten.join(",")

        self.bbox = extent.to_s
        extents =  extent.split(",").collect{|f| f.to_f}
        poly_array = [
          [ extents[0], extents[1] ],
          [ extents[2], extents[1] ],
          [ extents[2], extents[3] ],
          [ extents[0], extents[3] ],
          [ extents[0], extents[1] ]
        ]
        logger.error poly_array.inspect
        
        self.bbox_geom = GeoRuby::SimpleFeatures::Polygon.from_coordinates([poly_array]).as_wkt

        @bounds = extent
        save!
      end

    else
      extent = nil
    end
    extent
  end




  ##################
  #PRIVATE
  ##################

  private

  def delete_tileindex(custom_path=nil)
    tileindex = custom_path || tileindex_path
    if File.exist?(tileindex)
      basename = File.basename(tileindex, ".shp")
      basedir = File.dirname(tileindex)
      logger.info "deleting tileindex"
      File.delete(tileindex) #shp
      File.delete( File.join(basedir, (basename+ ".dbf") ) )
      File.delete( File.join(basedir, (basename+".shx") ) )
      File.delete( File.join(basedir, (basename+".qix") ) ) if File.exist?( File.join(basedir, (basename+".qix") ))
      result= true
    else
      result= false
    end

    result
  end
  

end
