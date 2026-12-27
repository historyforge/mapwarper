require 'test_helper'

class LayersControllerTest < ActionController::TestCase
  include Devise::Test::ControllerHelpers
  tests  Api::V1::LayersController
  
  setup do
    @layer_user = FactoryBot.create(:user)
    @layer = FactoryBot.create(:layer_with_maps, :user_id => @layer_user.id)
    request.env["devise.mapping"] = Devise.mappings[:user]
  end
  
  teardown do
    @layer.send(:delete_tileindex)
    FileUtils.rm_f(@fixture_tiff) if @fixture_tiff
  end
  
  def create_rectified_sheet
    map = create(:warped_map)
    @fixture_tiff = map.warped_filename
    FileUtils.cp(Rails.root.join('test/fixtures/data/100x70map_warped.tif'), @fixture_tiff)
    map
  end

  class CollectionTest < LayersControllerTest 
    setup do
      @warped_layer = FactoryBot.create(:layer_with_warped_maps)
      @index_layers = FactoryBot.create_list(:index_layer, 5)
    end
    
    #index
    test "index" do
      get 'index', format: :json
      assert_response :ok
      body = JSON.parse(response.body)
      assert_equal Layer.count, body["data"].length
    end
  
    test "sorting" do
      get 'index', params: { :sort_key => "name", :sort_order =>"asc" }
      assert_response :ok
      body = JSON.parse(response.body)
      assert_equal Layer.count, body["data"].length
      expected_names = ([@layer.name, @warped_layer.name] + @index_layers.map(&:name)).sort
      assert_equal expected_names, body.fetch("data").map { |record| record.fetch("attributes").fetch("name") }
    end
  
    #NOTE: percent sorting only gets those with maps in them
    #
    test "percent sorting" do
      get 'index', params: { :sort_key => "percent", :sort_order =>"desc" }
      assert_response :ok
      body = JSON.parse(response.body)
      assert_equal [@warped_layer.id.to_s, @layer.id.to_s], body.fetch("data").map { |layer| layer.fetch("id") }
    end
  
  
    #geosearch
    
    test "geosearch" do
      #intersects: POLYGON((26.779899697812 58.421402710855, 26.779213052304 58.328018921793, 26.849250894101 58.329392212808, 26.849937539609 58.422089356363, 26.779899697812 58.421402710855))
      #bbox = 26.849937539609, 58.328018921793, 26.779899697812, 58.421402710855
      
      #within: POLYGON((26.633644204648 58.428269165933, 26.63295755914 58.302613038003, 26.859550576718 58.301239746988, 26.85886393121 58.428955811441, 26.633644204648 58.428269165933))
      #bbox = 26.633644204648, 58.302613038003, 26.859550576718, 58.428269165933
      #this bbox intersects our map intersects (but does not encompass it)
      get :index, format: :json, params: { :bbox => "26.849937539609, 58.328018921793, 26.779899697812, 58.421402710855", :operation => "intersect" }
      assert_response :success
      body = JSON.parse(response.body)

      assert_equal [@warped_layer.id.to_s], body.fetch("data").map { |record| record.fetch("id") }
      
      #within, so expect 0
      get :index, format: :json, params: { :bbox => "26.849937539609, 58.328018921793, 26.779899697812, 58.421402710855", :operation => "within" }
      assert_response :success
      body = JSON.parse(response.body)
      assert_equal [], body["data"]
      
      # now with the bbox that encompasses it all
      
      get :index, format: :json, params: { :bbox => "26.633644204648, 58.302613038003, 26.859550576718, 58.428269165933", :operation => "intersect" }
      assert_response :success
      body = JSON.parse(response.body)
      assert_equal [@warped_layer.id.to_s], body.fetch("data").map { |record| record.fetch("id") }
      
      #within, so expect 0
      get :index, format: :json, params: { :bbox => "26.633644204648, 58.302613038003, 26.859550576718, 58.428269165933", :operation => "within" }
      assert_response :success
      body = JSON.parse(response.body)
      assert_equal [@warped_layer.id.to_s], body.fetch("data").map { |record| record.fetch("id") }
      
    end
    
    test "geosearch with query" do
      get :index, format: :json, params: { :bbox => "26.849937539609, 58.328018921793, 26.779899697812, 58.421402710855", :query =>"name",:operation => "intersect" }
      assert_response :success
      body = JSON.parse(response.body)
      assert_equal [@warped_layer.id.to_s], body.fetch("data").map { |record| record.fetch("id") }
      
      get :index, format: :json, params: { :bbox => "26.849937539609, 58.328018921793, 26.779899697812, 58.421402710855", :query =>"layer",:operation => "intersect" }
      assert_response :success
      body = JSON.parse(response.body)
      assert_equal [], body["data"]
      
    end
  
    test "maps layers" do
      map = @layer.maps.first
      get :index, format: :json, params: { :map_id => map.id }
      assert_response :success
      body = JSON.parse(response.body)
      assert_equal 1, body["data"].length
    end
  
  end

  class NormalUserTest < LayersControllerTest
    setup do
      sign_in @layer_user
    end

    test "update" do
      patch 'update', params: { :id => @layer.id, 'data' => {'type' => "layers", "attributes"=>{:name => "updated layer"}} }
      assert_response :ok
      body = JSON.parse(response.body)
      assert_equal "updated layer", body["data"]["attributes"]["name"]
    end

    test "update with maps" do
      warped_map = create_rectified_sheet
      before_count = @layer.maps.count
    
      patch 'update', params: { :id => @layer.id,  'data' => {'type' => "layers", "attributes"=>{:name => "updated layer"}, :map_ids => [warped_map.id]} }
      after_count = @layer.reload.maps.count
      
      assert_response :ok
      body = JSON.parse(response.body)
      assert_equal "updated layer", body["data"]["attributes"]["name"]
      assert_equal 1, after_count - before_count 
      assert_equal warped_map.title, @layer.maps.first.title
      assert File.file?(@layer.tileindex_path)
    end

    test "delete" do
      assert_difference('Layer.count', -1) do
        delete 'destroy', params: { :id => @layer.id }
      end
      assert_response :success
    end

    test "remove map" do
      map_id = @layer.maps.first.id
      patch "remove_map", params: { :id => @layer.id, :map_id => map_id }
      assert_equal 0, @layer.maps.count
    end

    #create
    test "create" do
      assert_difference('Layer.count', 1) do
       post 'create', params: { 'data' => {'type' => "layers", "attributes"=>{:name => "new layer", :description => "bar"}} }
      end
      assert_response :created
      
      body = JSON.parse(response.body)
      assert_equal "new layer", body["data"]["attributes"]["name"]
      id = body["data"]["id"]
      Layer.find(id).send(:delete_tileindex)#cleanup
    end

  
  end
  
  class EditorTest < LayersControllerTest
    setup do
      editor_user_sign_in
    end
    
    test "update" do
      patch 'update', params: { :id => @layer.id, 'data' => {'type' => "layers", "attributes"=>{:name => "updated layer"}} }
      assert_response :ok
      body = JSON.parse(response.body)
      assert_equal "updated layer", body["data"]["attributes"]["name"]
    end

    test "update with maps" do
      warped_map = create_rectified_sheet
      before_count = @layer.maps.count
    
      patch 'update', params: { :id => @layer.id,  'data' => {'type' => "layers", "attributes"=>{:name => "updated layer"}, :map_ids => [warped_map.id]} }
      after_count = @layer.reload.maps.count
      
      assert_response :ok
      body = JSON.parse(response.body)
      assert_equal "updated layer", body["data"]["attributes"]["name"]
      assert_equal 1, after_count - before_count 
      assert_equal warped_map.title, @layer.maps.first.title
      assert File.file?(@layer.tileindex_path)
    end
    
    test "delete" do
      assert_difference('Layer.count', -1) do
        delete 'destroy', params: { :id => @layer.id }
      end
      assert_response :success
    end

    test "remove map" do
      map_id = @layer.maps.first.id
      patch "remove_map", params: { :id => @layer.id, :map_id => map_id }
      assert_equal 0, @layer.maps.count
    end
  
  end


  class MemberTest < LayersControllerTest
    
    setup do 
      admin_sign_in
    end
  
    test "get layer" do
      get 'show', format: :json, params: { :id => @layer.id }
      assert_response :ok
      assert_response :success
      body = JSON.parse(response.body)
      assert_equal @layer.name, body["data"]["attributes"]["name"]
    end
    
    #create
    test "create" do
      assert_difference('Layer.count', 1) do
       post 'create', params: { 'data' => {'type' => "layers", "attributes"=>{:name => "new layer", :description => "bar"}} }
      end
      assert_response :created
      
      body = JSON.parse(response.body)
      assert_equal "new layer", body["data"]["attributes"]["name"]
      id = body["data"]["id"]
      Layer.find(id).send(:delete_tileindex)#cleanup
    end
    
    test "create with maps" do
      warped_map = create_rectified_sheet
      assert_difference('Layer.count', 1) do
        post 'create', params: { 'data' => {'type' => "layers", "attributes"=>{:name => "new layer", :description => "bar"}, :map_ids => [warped_map.id]} }
      # puts response.body
      end
      assert_response :created
      
      body = JSON.parse(response.body)
      assert_equal "new layer", body["data"]["attributes"]["name"]
      id = body["data"]["id"]
      assert_equal 1, Layer.find(id).maps.count
      assert_equal warped_map.title, Layer.find(id).maps.first.title
      assert File.file?(Layer.find(id).tileindex_path)
      
      Layer.find(id).send(:delete_tileindex)  #cleanup
    end

    
  
    #visibility (patch)
    test "visible" do
      patch 'toggle_visibility', params: { :id => @layer.id }
      assert_response :ok
      body = JSON.parse(response.body)
      assert_equal false, body["data"]["attributes"]["is_visible"]
    end
    
 
    
    test "merge" do
      dest_layer = FactoryBot.create(:layer_with_warped_maps)
      assert_equal 1, dest_layer.maps.count
      FileUtils.cp(Rails.root.join('test/fixtures/data/100x70map_warped.tif'), dest_layer.maps.first.warped_filename)
      patch 'merge', params: { :id =>@layer.id, :dest_id => dest_layer.id }
      
      assert_response :ok
      assert_equal 2, dest_layer.maps.count
      
      body = JSON.parse(response.body)
      assert_equal dest_layer.id, body["data"]["id"].to_i
    end

  end
  
end
