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

  with_options if: -> { group && !group.memberships_changeable? } do
    validates :group_id, uniqueness: true
    validates :user_id, presence: true, uniqueness: {
      conditions: ->(membership) { where(group: membership.group.class.all) }
    }
  end

  after_create :create_signing_tags!, if: -> { group.is_a?(SignerGroup) }
  after_destroy :destroy_all_signature_requests!, if: :previously_persisted?, unless: :destroyed_with_user?

  def readonly?
    super || (persisted? && !destroyed_with_user? && !original_group.memberships_changeable?)
  end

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
    signers = original_group
    return unless signers.is_a?(SignerGroup)

    tenant = signers.tenant
    owner = tenant.users.find(user_id_in_database)
    tenant.signature_requested_from_tags.where(owner: owner).find_tag_containing_group(owner.user_group)&.destroy
  end

  private

  def destroyed_with_user?
    destroyed_by_association&.active_record == User
  end

  def original_group
    will_save_change_to_group_id? ? Group.find(group_id_in_database) : group
  end
end
