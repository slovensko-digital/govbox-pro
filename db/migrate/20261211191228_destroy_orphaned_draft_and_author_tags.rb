class DestroyOrphanedDraftAndAuthorTags < ActiveRecord::Migration[8.1]
  def up
    DraftTag.where(owner_id: nil, visible: false).destroy_all
    AuthorTag.where(owner_id: nil).destroy_all
  end
end
