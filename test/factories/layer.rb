FactoryBot.define do
  
  factory :layer, :class => Layer do
    name { "name" }
    description { "description" }
    
    
    factory :layer_with_maps do
       
      after(:create) do |layer|
        map1 =  FactoryBot.create(:another_available_map)
        layer.maps << map1
        layer.update_counts
      end
        
    end
    
    factory :layer_with_warped_maps do
       
      after(:create) do |layer|
        map1 =  FactoryBot.create(:warped_map)
        layer.maps << map1
        layer.update!(bbox: map1.bbox, bbox_geom: map1.bbox_geom)
        layer.update_counts
      end
        
    end
    
    factory :index_layer, :parent => :layer do
      sequence :name do |n|
        "layer #{n}"
      end
      sequence :description do | n|
        "layer_desc #{n}"
      end
    end
 
  end
  
end
