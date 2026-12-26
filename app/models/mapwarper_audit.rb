class MapwarperAudit < Audited::Audit
  module ChangesCoder
    def self.load(payload)
      Audited::YAMLIfTextColumnType.load(payload)
    end

    def self.dump(changes)
      if changes&.key?('tag_list')
        tags = changes.fetch('tag_list')
        # Keep tag values without serializing the gem's parser or owner.
        tags = case tags
        when ActsAsTaggableOn::TagList
          tags.to_a
        when Array
          tags.map { |value| value.is_a?(ActsAsTaggableOn::TagList) ? value.to_a : value }
        else
          tags
        end
        changes = changes.merge('tag_list' => tags)
      end
      Audited::YAMLIfTextColumnType.dump(changes)
    end
  end

  serialize :audited_changes, coder: ChangesCoder
end
