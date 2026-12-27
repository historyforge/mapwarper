class LayerSerializer < ActiveModel::Serializer
  delegate :rectified_imagery?, to: :object
  attributes :id, :name, :description, :created_at, :updated_at, :bbox, :maps_count, :rectified_maps_count, :is_visible, :source_uri, :rectified_percent
  has_many :maps 
  link(:self) {   api_v1_layer_url(object) }

  link(:kml, if: :rectified_imagery?){     layer_url(:id => object.id, :format => :kml)}
  link(:tiles, if: :rectified_imagery?) {  "#{tile_layer_base_url(:id => object.id)}/{z}/{x}/{y}.png" }
  link(:wms, if: :rectified_imagery?) {    wms_layer_url(:id=>object.id, :request => "GetCapabilities", :service => "WMS", :version => "1.1.1") }

end


