require 'test_helper'

class MapsControllerTest < ActionController::TestCase
  include Devise::Test::ControllerHelpers
  tests  Api::V1::MapsController

  Paperclip::DataUriAdapter.register #enable this in the test environment as we use that to mock tests
  
  setup do
    @map = FactoryGirl.create(:available_map)
    @warped_map = FactoryGirl.create(:warped_map, :upload_file_name => "different.png")
  end


  
  class SingleMapTest < MapsControllerTest
    
    def cleanup_images(map)
      FileUtils.rm_f(map.masked_src_filename)
      if File.exists?(map.temp_filename)
        File.delete(map.temp_filename)
      end
      if File.exists?(map.warped_filename)
        File.delete(map.warped_filename)
      end
      if File.exists?(map.warped_png_filename)
        File.delete(map.warped_png_filename)
      end
      if File.exists?(map.warped_png_filename+".aux.xml")
        File.delete(map.warped_png_filename+".aux.xml")
      end
      
    end
    
    def cleanup_gml(map)
      unless map.masking_file_gml == File.join(Rails.root, "/test/fixtures/data/", "test") + ".gml"
        
        if File.exists?(map.masking_file_gml)
          File.delete(map.masking_file_gml)
        end
        if File.exists?(map.masking_file_gml+".ol")
          File.delete(map.masking_file_gml+".ol")
        end
        if File.exists?(map.masking_file_gfs)
          File.delete(map.masking_file_gfs)
      end
      end
    end
    
    class LoggedOut < SingleMapTest   
      test "get a map" do
        get :show, format: :json, params: { :id => @map.id }
        assert_response :success
        assert_equal @map.id.to_s, JSON.parse(response.body).fetch("data").fetch("id")
      end 

      test "get map with bbox" do
        get :show, format: :json, params: { :id => @warped_map.id }
        assert_response :success
        body = JSON.parse(response.body)
        assert_equal @warped_map.id.to_s, body.fetch("data").fetch("id")
        assert_not_nil body["data"]["attributes"]["bbox"]
        assert_equal body["data"]["attributes"]["bbox"], @warped_map.bbox
      end

      #  test "get map in geojson format" do skip end
      test "get map gcps" do
        gcp_1 = FactoryGirl.create(:gcp_1, :map => @warped_map)
        FactoryGirl.create(:gcp_2, :map => @warped_map)
        FactoryGirl.create(:gcp_3, :map => @warped_map)
        get :gcps, format: :json, params: { :id => @warped_map.id }
        assert_response :success
        body = JSON.parse(response.body)
        assert_equal 3, body["data"].length
        first = body["data"][0]["attributes"]
        assert_equal @warped_map.id, first["map_id"]
        assert_equal gcp_1.x , first["x"]
      end
      
          
      test "get_status" do
        get "status", format: :json, params: { :id =>@map.id }
        assert_response :ok   
        assert_equal @map.status.to_s, response.body
      end
    end
    
    class LoggedIn < SingleMapTest
      setup do
        @user = FactoryGirl.create(:user)
        request.env["devise.mapping"] = Devise.mappings[:user]
        sign_in @user
        @warped_map = FactoryGirl.create(:warped_map, :upload_file_name => "different2.png", :owner_id => @user.id)
      end
      
      #editor or owner role needed
      test "update map when they own it" do
        params = {:id => @warped_map.id, :format => :json, 'data' => {'type' => "maps", "attributes"=>{"title"=>"foojson"}} }
        patch 'update', params: params
        body = JSON.parse(response.body)
        assert_equal body["data"]["attributes"]["title"], "foojson"
      end
      
      test "not be allowed to update map when they dont own it" do
        params = {:id => @map.id, :format => :json, 'data' => {'type' => "maps", "attributes"=>{"title"=>"foojson"}} }
        patch 'update', params: params
        body = JSON.parse(response.body)
        assert_response :unauthorized
        assert body["errors"][0]["title"].include?("Unauthorized")
      end
      
     test "not create map basic without a title " do

        assert_difference('Map.count', 0) do
          post 'create', format: :json, params: { 'data' => {'type' => "maps", "attributes"=>{"description"=>"foo", "wrong"=>"new map"}} }
        end
        assert_response :unprocessable_entity
        body = JSON.parse(response.body)
        
        assert body["errors"][0]["source"]["pointer"].include?("title")
        assert body["errors"][0]["detail"].include?("blank")
      end

      test "create map basic" do

        assert_difference('Map.count', 1) do
          post 'create', format: :json, params: { 'data' => {'type' => "maps", "attributes"=>{"description"=>"foo", "title"=>"new map"}} }
        end
        assert_response :created
        body = JSON.parse(response.body)
        #puts body.inspect
        assert_equal "new map", body["data"]["attributes"]["title"]
      end
      
      test "create map from file upload" do
        image_data = Base64.encode64(File.open(File.join(Rails.root, "/test/fixtures/data/100x70map.png"), "rb").read)
        upload = "data:image/png;base64,#{image_data}"

        assert_difference('Map.count', 1) do
          post 'create', format: :json, params: { 'data' => {'type' => "maps", "attributes"=>{"description"=>"poo", "title"=>"new map", "upload" => upload, "upload_file_name" => "100x70map2.png"}} }
        end
        assert_response :created
        body = JSON.parse(response.body)
      
        assert_equal "new map", body["data"]["attributes"]["title"]
        assert_equal 100, body["data"]["attributes"]["width"]
      end
      
      test "create map from URL" do
        
        stub_request(:get, "http://example.com/100x70map.png")
        .to_return(
          status: 200,
          body:  File.read(File.join(Rails.root, "/test/fixtures/data/100x70map.png")),
          headers: {"Content-Type" => 'image/png'}
        )
        assert_difference('Map.count', 1) do
          post 'create', format: :json, params: { 'data' => {'type' => "maps", "attributes"=>{"description"=>"poo", "title"=>"new map", "upload_url" => "http://example.com/100x70map.png"}} }
        end
        assert_response :created
        body = JSON.parse(response.body)
        assert_equal "new map", body["data"]["attributes"]["title"]
        assert_equal 100, body["data"]["attributes"]["width"]
      end
      
      
      
      test "rectify no gcps" do
        patch :rectify, format: :json, params: { :id => @warped_map.id, :warp => 1 }
        assert_response :unprocessable_entity
        body = JSON.parse(response.body)
        assert body["errors"][0]["detail"].include?("3 control points")
      end
    
      test "rectify" do
        assert_equal :available, @map.status
        gcp_1 = FactoryGirl.create(:gcp_1, :map => @map)
        FactoryGirl.create(:gcp_2, :map => @map)
        FactoryGirl.create(:gcp_3, :map => @map)
        patch :rectify, format: :json, params: { :id => @map.id, :warp => 1 }
        assert_response :ok
        body = JSON.parse(response.body)
        assert_equal "warped", body["data"]["attributes"]["status"] 
      
        #cleanup from test
        cleanup_images(@map)
      end

      #          post   'mask'   => 'mask'
      #          delete 'mask'   => 'delete_mask'
      #          patch  'crop'   => 'crop'
      #          patch  'mask_rectify' => 'crop_and_rectify'
    
      test "save_mask" do
        test_gml = @warped_map.masking_file_gml

        assert !File.exists?(test_gml)
        output = '<wfs:FeatureCollection xmlns:wfs="http://www.opengis.net/wfs"><gml:featureMember xmlns:gml="http://www.opengis.net/gml"><feature:features xmlns:feature="http://mapserver.gis.umn.edu/mapserver" fid="OpenLayers.Feature.Vector_207"><feature:geometry><gml:Polygon><gml:outerBoundaryIs><gml:LinearRing><gml:coordinates decimal="." cs="," ts=" ">1490.0376070686068,5380.396178794179 3342.4880893970894,5380.214910602912 3582.659,5126.446 3555.463,4813.692 3637.051,4487.34 4276.157,3753.048 4575.313,3113.942 4546.465124740124,1412.519663201663 2417.4615530145525,1317.354124740125 1431.415054054054,1294.9324823284824 1447.7525384615387,2187.807392931393 1434.5375363825372,5034.563750519751 1490.0376070686068,5380.396178794179</gml:coordinates></gml:LinearRing></gml:outerBoundaryIs></gml:Polygon></feature:geometry></feature:features></gml:featureMember></wfs:FeatureCollection>'
      
        post 'mask', format: :json, params: { :id => @warped_map.id, :output => output }
        assert_response :ok
        assert File.exists?(test_gml)
      
        #cleanup
        cleanup_gml(@warped_map)
      end

      test "delete_mask" do
        test_gml = @warped_map.masking_file_gml

        output = '<wfs:FeatureCollection xmlns:wfs="http://www.opengis.net/wfs"><gml:featureMember xmlns:gml="http://www.opengis.net/gml"><feature:features xmlns:feature="http://mapserver.gis.umn.edu/mapserver" fid="OpenLayers.Feature.Vector_207"><feature:geometry><gml:Polygon><gml:outerBoundaryIs><gml:LinearRing><gml:coordinates decimal="." cs="," ts=" ">1490.0376070686068,5380.396178794179 3342.4880893970894,5380.214910602912 3582.659,5126.446 3555.463,4813.692 3637.051,4487.34 4276.157,3753.048 4575.313,3113.942 4546.465124740124,1412.519663201663 2417.4615530145525,1317.354124740125 1431.415054054054,1294.9324823284824 1447.7525384615387,2187.807392931393 1434.5375363825372,5034.563750519751 1490.0376070686068,5380.396178794179</gml:coordinates></gml:LinearRing></gml:outerBoundaryIs></gml:Polygon></feature:geometry></feature:features></gml:featureMember></wfs:FeatureCollection>'
        post 'mask', format: :json, params: { :id => @warped_map.id, :output => output }
        assert_response :ok
        assert File.exists?(test_gml)
      
        delete 'delete_mask', format: :json, params: { :id => @warped_map.id }
        assert_response :ok
      
        assert !File.exists?(test_gml)
      
        body = JSON.parse(response.body)
        assert_equal "unmasked", body["data"]["attributes"]["mask_status"] 
        cleanup_images(@map)
      end
     
    
      test "cropping keeps pixels inside the mask and burns the outside" do
        post :mask, format: :json, params: { id: @map.id, output: rectangular_mask }
        assert_response :ok
        inside = raster_pixel(@map.unwarped_filename, 50, 35)
        outside = raster_pixel(@map.unwarped_filename, 4, 4)
        refute_equal [17, 17, 17], outside

        patch :crop, format: :json, params: { id: @map.id }

        assert_response :ok
        assert_equal "masked", JSON.parse(response.body).dig("data", "attributes", "mask_status")
        assert_equal :masked, @map.reload.mask_status
        assert_equal inside, raster_pixel(@map.masked_src_filename, 50, 35)
        assert_equal [17, 17, 17], raster_pixel(@map.masked_src_filename, 4, 4)
        assert_equal outside, raster_pixel(@map.unwarped_filename, 4, 4)
      ensure
        cleanup_gml(@map)
        FileUtils.rm_f(@map.masked_src_filename)
      end

      test "a failed GDAL crop is reported and leaves no masked raster" do
        refute File.exist?(@map.masked_src_filename)
        post :mask, format: :json, params: { id: @map.id, output: rectangular_mask.sub('feature:features', 'feature:other').sub('/feature:features', '/feature:other') }
        assert_response :ok

        patch :crop, format: :json, params: { id: @map.id }

        assert_response :unprocessable_entity
        assert_equal "Mask error", JSON.parse(response.body).fetch("errors").first.fetch("title")
        assert_equal :unmasked, @map.reload.mask_status
        refute File.exist?(@map.masked_src_filename)
      ensure
        cleanup_gml(@map)
        FileUtils.rm_f(@map.masked_src_filename)
      end

      def rectangular_mask
        <<~GML
          <wfs:FeatureCollection xmlns:wfs="http://www.opengis.net/wfs" xmlns:gml="http://www.opengis.net/gml" xmlns:feature="http://mapserver.gis.umn.edu/mapserver">
            <gml:featureMember><feature:features><feature:geometry>
              <gml:Polygon><gml:outerBoundaryIs><gml:LinearRing>
                <gml:coordinates decimal="." cs="," ts=" ">20,15 80,15 80,55 20,55 20,15</gml:coordinates>
              </gml:LinearRing></gml:outerBoundaryIs></gml:Polygon>
            </feature:geometry></feature:features></gml:featureMember>
          </wfs:FeatureCollection>
        GML
      end

      def raster_pixel(filename, x, y)
        stdout, stderr, status = Open3.capture3('gdallocationinfo', '-valonly', '-b', '1', '-b', '2', '-b', '3', filename, x.to_s, y.to_s)
        assert status.success?, stderr
        stdout.lines.map { |value| Integer(value) }
      end

      #clip and rectify apply and warp
      test "mask_crop_rectify" do      
        FactoryGirl.create(:gcp_1, :map => @map)
        FactoryGirl.create(:gcp_2, :map => @map)
        FactoryGirl.create(:gcp_3, :map => @map)
      
        assert_equal :available, @map.status
        assert_equal :unmasked, @map.mask_status
        output = '<wfs:FeatureCollection xmlns:wfs="http://www.opengis.net/wfs"><gml:featureMember xmlns:gml="http://www.opengis.net/gml"><feature:features xmlns:feature="http://mapserver.gis.umn.edu/mapserver" fid="OpenLayers.Feature.Vector_207"><feature:geometry><gml:Polygon><gml:outerBoundaryIs><gml:LinearRing><gml:coordinates decimal="." cs="," ts=" ">1490.0376070686068,5380.396178794179 3342.4880893970894,5380.214910602912 3582.659,5126.446 3555.463,4813.692 3637.051,4487.34 4276.157,3753.048 4575.313,3113.942 4546.465124740124,1412.519663201663 2417.4615530145525,1317.354124740125 1431.415054054054,1294.9324823284824 1447.7525384615387,2187.807392931393 1434.5375363825372,5034.563750519751 1490.0376070686068,5380.396178794179</gml:coordinates></gml:LinearRing></gml:outerBoundaryIs></gml:Polygon></feature:geometry></feature:features></gml:featureMember></wfs:FeatureCollection>'
        patch 'mask_crop_rectify', format: :json, params: { :id => @map.id, :output => output }
        assert_response :ok
            
        body = JSON.parse(response.body)
        assert_equal "masked", body["data"]["attributes"]["mask_status"] 
        assert_equal "warped", body["data"]["attributes"]["status"] 
      
        #cleanup
        cleanup_images(@map)
        cleanup_gml(@map)
      end
    
    end
    class LoggedInEditor < SingleMapTest
      setup do
        editor_user_sign_in
      end
      test "update map" do
        params = {:id => @map.id, :format => :json, 'data' => {'type' => "maps", "attributes"=>{"title"=>"foojson"}} }  
        patch 'update', params: params
        assert_response :success
        body = JSON.parse(response.body)
        assert_equal "foojson", body["data"]["attributes"]["title"]
      end
   
      test "delete map" do   
        Map.any_instance.stubs(:delete_images).returns(true)
        assert_difference('Map.count', -1) do
          delete 'destroy', params: { :id => @map.id }
        end
        assert_response :success
      end


    end
    
    class LoggedInAdmin < SingleMapTest
      setup do
        admin_sign_in
      end
          
      test "failed GDAL rectification preserves the published raster and bounds" do
        %i[gcp_1 gcp_2 gcp_3].each { |point| create(point, map: @map) }
        patch :rectify, format: :json, params: { id: @map.id }
        assert_response :ok
        patch :publish, format: :json, params: { id: @map.id }
        assert_response :ok
        raster = File.binread(@map.warped_filename)
        bounds = @map.reload.bbox
        rectified_at = @map.rectified_at

        @map.gcps.destroy_all
        [10, 30, 50].each do |x|
          @map.gcps.create!(x: x, y: 10, lon: -76.5 + x / 1000.0, lat: 42.4)
        end
        patch :rectify, format: :json, params: { id: @map.id, transform_options: 'p1' }

        assert_response :unprocessable_entity
        assert_equal 'Rectification failed', JSON.parse(response.body).fetch('errors').first.fetch('title')
        assert_equal :published, @map.reload.status
        assert_equal bounds, @map.bbox
        assert_equal rectified_at, @map.rectified_at
        assert_equal raster, File.binread(@map.warped_filename)
      ensure
        cleanup_images(@map)
      end

      test "publish" do
        assert_equal :warped, @warped_map.status
        patch "publish", format: :json, params: { :id => @warped_map.id }
        assert_response :ok
        body = JSON.parse(response.body)
        assert_equal "published", body["data"]["attributes"]["status"] 
      end
    
      test "unpublish" do
        @warped_map.status = :published
        @warped_map.save
        patch "unpublish", format: :json, params: { :id => @warped_map.id }
        assert_response :ok   
        body = JSON.parse(response.body)
        assert_equal "warped", body["data"]["attributes"]["status"] 
      end
    end
    #get layers
  
  end

  class CollectionMapTest < MapsControllerTest  
    setup do
      @index_maps = FactoryGirl.create_list(:index_map, 5)
    end
    
    
    test "layers maps" do
      layer = FactoryGirl.create(:layer_with_maps)
      get :index, format: :json, params: { :layer_id => layer.id }
      assert_response :success
      body = JSON.parse(response.body)
      assert_equal 1, body["data"].length
    end
    
    test "get list of maps" do
      get :index, format: :json, params: { :foo=>"bar" }
      assert_response :success
      body = JSON.parse(response.body)
      assert_equal 7, body["data"].length
    end
    
    test "search maps" do
      get :index, format: :json, params: { :query=>"title" }
      assert_response :success
      body = JSON.parse(response.body)
      assert_equal 2, body["data"].length
      assert_equal "title", body["data"][0]["attributes"]["title"]
    end

    test "sort maps" do
      expected_titles = ([@map.title, @warped_map.title] + @index_maps.map(&:title)).sort
      get :index, format: :json, params: { sort_order: "asc", sort_key: "title" }
      assert_response :success
      body = JSON.parse(response.body)
      assert_equal expected_titles, body.fetch("data").map { |record| record.fetch("attributes").fetch("title") }

      get :index, format: :json, params: { sort_order: "desc", sort_key: "title" }
      assert_response :success
      body = JSON.parse(response.body)
      assert_equal expected_titles.reverse, body.fetch("data").map { |record| record.fetch("attributes").fetch("title") }
    end

    test "sort and query maps" do
      get :index, format: :json, params: { query: "map", sort_order: "asc", sort_key: "title" }
      assert_response :success
      body = JSON.parse(response.body)
      assert_equal @index_maps.map(&:title).sort, body.fetch("data").map { |record| record.fetch("attributes").fetch("title") }
    end

    test "get warped" do
      get :index, format: :json, params: { :show_warped => "1" }
      assert_response :success
      body = JSON.parse(response.body)
      assert_equal 1, body["data"].length
      assert_equal "title", body["data"][0]["attributes"]["title"]
      assert_equal "warped", body["data"][0]["attributes"]["status"]
    end   
    
    test "geosearch" do
      #intersects: POLYGON((26.779899697812 58.421402710855, 26.779213052304 58.328018921793, 26.849250894101 58.329392212808, 26.849937539609 58.422089356363, 26.779899697812 58.421402710855))
      #bbox = 26.849937539609, 58.328018921793, 26.779899697812, 58.421402710855
      
      #within: POLYGON((26.633644204648 58.428269165933, 26.63295755914 58.302613038003, 26.859550576718 58.301239746988, 26.85886393121 58.428955811441, 26.633644204648 58.428269165933))
      #bbox = 26.633644204648, 58.302613038003, 26.859550576718, 58.428269165933
      #this bbox intersects our map intersects (but does not encompass it)
      get :index, format: :json, params: { :bbox => "26.849937539609, 58.328018921793, 26.779899697812, 58.421402710855", :operation => "intersect" }
      assert_response :success
      body = JSON.parse(response.body)
      assert_equal "title", body["data"][0]["attributes"]["title"]
      assert_equal "warped", body["data"][0]["attributes"]["status"]
      
      #within, so expect 0
      get :index, format: :json, params: { :bbox => "26.849937539609, 58.328018921793, 26.779899697812, 58.421402710855", :operation => "within" }
      assert_response :success
      body = JSON.parse(response.body)
      assert_equal [], body["data"]
      
      # now with the bbox that encompasses it all
      
      get :index, format: :json, params: { :bbox => "26.633644204648, 58.302613038003, 26.859550576718, 58.428269165933", :operation => "intersect" }
      assert_response :success
      body = JSON.parse(response.body)
      assert_equal "title", body["data"][0]["attributes"]["title"]
      assert_equal "warped", body["data"][0]["attributes"]["status"]
      
      #within, so expect 0
      get :index, format: :json, params: { :bbox => "26.633644204648, 58.302613038003, 26.859550576718, 58.428269165933", :operation => "within" }
      assert_response :success
      body = JSON.parse(response.body)
      assert_equal "title", body["data"][0]["attributes"]["title"]
      assert_equal "warped", body["data"][0]["attributes"]["status"]
      
    end
    
    test "geosearch with query" do
      get :index, format: :json, params: { :bbox => "26.849937539609, 58.328018921793, 26.779899697812, 58.421402710855", :query =>"title",:operation => "intersect" }
      assert_response :success
      body = JSON.parse(response.body)
      assert_equal "title", body["data"][0]["attributes"]["title"]
      assert_equal "warped", body["data"][0]["attributes"]["status"]
      
      get :index, format: :json, params: { :bbox => "26.849937539609, 58.328018921793, 26.779899697812, 58.421402710855", :query =>"map",:operation => "intersect" }
      assert_response :success
      body = JSON.parse(response.body)
      assert_equal [], body["data"]
      
    end
    


  end
  
end
