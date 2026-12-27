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
  
  # A shared deletion or merge can change several mosaics in one transaction.
  # Validate all inputs and database writes before publishing any files.
  def self.refresh_indexes(layers)
    return if layers.empty?

    transaction do
      Dir.mktmpdir('indexes-', layers.first.tileindex_dir) do |directory|
        staged = layers.map do |layer|
          index = MosaicIndex.new(File.join(directory, layer.tileindex_filename))
          layer.stage_index(index)
          [index, layer.tileindex_path]
        end
        staged.each { |index, path| index.install(path) }
      end
    end
    true
  end

  def update_layer
    Layer.refresh_indexes([self])
  end

  def stage_index(index)
    paths = rectified_paths
    if paths.empty?
      self.bbox = self.bbox_geom = nil
    else
      assign_extent(index.build(paths))
    end
    self.maps_count = maps.real_maps.count
    self.rectified_maps_count = paths.length
    save!
    touch
  end

  def rectified_paths
    paths = maps.warped.map(&:warped_filename)
    missing = paths.reject { |file| File.file?(file) }
    raise MosaicIndex::Error, "Missing rectified TIFFs for mosaic #{id}: #{missing.join(', ')}" if missing.any?
    paths
  end

  def update_counts
    update_attribute(:maps_count, self.maps.real_maps.length)
    update_attribute(:rectified_maps_count, self.maps.warped.count)
  end

  #def rectified_maps_count
  #  self.maps.warped.count 
  #end


  def rectified_imagery?
    rectified_maps_count.positive?
  end

  def rectified_percent
    percent = ((self.rectified_maps_count.to_f / self.maps_count.to_f) * 100).to_f
    percent.nan? ? 0 : percent
  end

  def publish
    #empty method for publish action of layer
  end

  def merge(destination_layer_id)
    transaction do
      destination = Layer.find(destination_layer_id)
      raise ArgumentError, "Cannot merge a mosaic into itself" if destination == self

      Layer.where(id: [id, destination.id]).order(:id).lock.load
      maps.reset
      destination.maps << (maps.to_a - destination.maps.to_a)
      maps.clear
      Layer.refresh_indexes([destination, self])
    end
  end

  def remove_map(map_id)
    with_lock do
      layers_maps.find_by!(map_id: map_id).destroy!
      update_layer
    end
  end

  def get_bounds
    update_layer if bbox.blank? && maps.warped.exists?
    bbox
  end

  private

  def assign_extent(extent)
    west, south, east, north = extent
    corners = [[west, south], [east, south], [east, north], [west, north], [west, south]]
    self.bbox = extent.join(',')
    self.bbox_geom = GeoRuby::SimpleFeatures::Polygon.from_coordinates([corners]).as_wkt
  end

  def delete_tileindex
    MosaicIndex.new(tileindex_path).delete
  end
end
