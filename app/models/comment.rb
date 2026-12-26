class Comment < ActiveRecord::Base

  belongs_to :commentable, :polymorphic => true
  
  default_scope -> { order('created_at ASC') }

  # NOTE: Comments belong to a user
  belongs_to :user

  def self.find_commentable(type, id)
    case type
    when 'Map' then Map.find(id)
    when 'Layer' then Layer.find(id)
    else raise ActiveRecord::RecordNotFound, "Unknown comment target"
    end
  end

end
