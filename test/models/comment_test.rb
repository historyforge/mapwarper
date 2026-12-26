require 'test_helper'

class CommentTest < ActiveSupport::TestCase
  test 'map and mosaic comments keep their stored targets, ordering and deletion behavior' do
    user = create(:user)
    map = create(:basic_map)
    layer = create(:layer)
    earlier = Time.utc(2025, 6, 1)
    later = Time.utc(2025, 6, 2)

    map_comment = Comment.create!(commentable_type: 'Map', commentable_id: map.id,
                                  user: user, comment: 'Map note', created_at: later)
    older_comment = Comment.create!(commentable: map, user: user, comment: 'Older note', created_at: earlier)
    layer_comment = Comment.create!(commentable_type: 'Layer', commentable_id: layer.id,
                                    user: user, comment: 'Mosaic note')

    assert_equal map, Comment.find_commentable('Map', map.id)
    assert_equal layer, Comment.find_commentable('Layer', layer.id)
    assert_equal [older_comment, map_comment], map.comments.to_a
    assert_equal [layer_comment], layer.comments.to_a

    map.destroy!
    refute Comment.exists?(map_comment.id)
    refute Comment.exists?(older_comment.id)
    assert Comment.exists?(layer_comment.id)
    layer.destroy!
    refute Comment.exists?(layer_comment.id)
  end
end
