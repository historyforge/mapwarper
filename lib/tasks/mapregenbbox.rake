namespace :warper do
  desc "Regenerate all bounds from rectified TIFFs, replacing existing values"
  task map_regenbbox: :environment do
    MapBoundsMaintenance.run(Map.warped, missing_only: false)
  end
end
