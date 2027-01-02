# == Schema Information
#
# Table name: group_memberships
#
#  id         :bigint           not null, primary key
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  group_id   :bigint           not null
#  user_id    :bigint           not null
#
class GroupMembership < ApplicationRecord
  include AuditableEvents
  include TagCreation

  belongs_to :group, inverse_of: :group_memberships
  belongs_to :user

  with_options if: -> { group&.single_user? } do
    validates :group_id, uniqueness: true
    validates :user_id, presence: true, uniqueness: {
      conditions: ->(membership) { where(group: membership.group.class.all) }
    }
  end

  with_options on: :update, if: -> { original_group&.single_user? } do
    validates :group_id, unchanged: true
    validates :user_id, unchanged: true
  end

  after_create :create_signing_tags!, if: -> { group.is_a?(SignerGroup) }
  after_destroy :destroy_all_signature_requests!, if: -> { group.is_a?(SignerGroup) }

  def create_signing_tags!
    user_group = user.user_group
    tenant = group.tenant

    find_or_create_signing_tag(
      tags_scope: tenant.signature_requested_from_tags,
      user_group: user_group,
      tag_name: "Na podpis: #{user.name}",
      owner: user,
      color: "yellow",
      icon: "pencil"
    )

    find_or_create_signing_tag(
      tags_scope: tenant.signed_by_tags,
      user_group: user_group,
      tag_name: "Podpísané: #{user.name}",
      owner: user,
      color: "green",
      icon: "fingerprint"
    )
  end

  def destroy_all_signature_requests!
    tag = group.tenant.signature_requested_from_tags.find_tag_containing_group(user.user_group)
    tag.destroy if tag
  end

  private

  def original_group
    group_id_changed? ? Group.find_by(id: group_id_was) : group
  end
end
