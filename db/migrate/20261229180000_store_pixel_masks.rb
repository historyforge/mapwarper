class StorePixelMasks < ActiveRecord::Migration[8.1]
  def change
    add_column :maps, :draft_mask, :jsonb
    add_column :maps, :applied_mask, :jsonb
    # Existing file-backed masks remain identifiable until the separate import.
    add_check_constraint :maps, <<~SQL.squish, name: 'maps_mask_state'
      (draft_mask IS NULL AND applied_mask IS NULL) OR
      (draft_mask IS NOT NULL AND mask_status IS NOT NULL AND
       ((mask_status = 0 AND applied_mask IS NULL) OR
        (mask_status = 2 AND applied_mask IS NOT NULL)))
    SQL
  end
end
