# == Schema Information
#
# Table name: groups
#
#  id                     :bigint           not null, primary key
#  all_boxes_permission   :boolean          default(FALSE), not null
#  can_manage_access_tags :boolean          default(FALSE), not null
#  group_type             :enum
#  name                   :string           not null
#  type                   :string           not null
#  created_at             :datetime         not null
#  updated_at             :datetime         not null
#  tenant_id              :bigint           not null
#
class UserGroup < Group
  has_many :users, through: :group_memberships,
                   before_remove: ->(*) { raise ActiveRecord::DeleteRestrictionError, :users }

  validates :users, length: { is: 1 }, on: :create

  def signed_by_tag
    tenant.signed_by_tags.find_tag_containing_group(self)
  end

  def signature_requested_from_tag
    tenant.signature_requested_from_tags.find_tag_containing_group(self)
  end
end
