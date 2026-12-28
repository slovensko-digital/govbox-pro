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

  belongs_to :group
  belongs_to :user

  scope :personal, -> { where(group: UserGroup.all) }

  with_options if: :personal? do
    validates :group_id, uniqueness: true
    validates :user_id, presence: true, uniqueness: { conditions: -> { personal } }
  end
  validate :preserve_personal_membership, on: :update, if: :personal_in_database?

  after_create :create_signing_tags!, if: ->(membership) { membership.group.is_a?(SignerGroup) }

  with_options unless: :destroyed_with_user? do
    before_destroy :prevent_personal_membership_removal, if: :personal_in_database?
    after_destroy :destroy_all_signature_requests!, if: ->(membership) { membership.group.is_a?(SignerGroup) }
  end

  def personal?
    group.is_a?(UserGroup)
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
    tag = group.tenant.signature_requested_from_tags.find_tag_containing_group(user.user_group)
    tag.destroy if tag
  end

  private

  def destroyed_with_user?
    destroyed_by_association&.active_record == User
  end

  def personal_in_database?
    UserGroup.exists?(group_id_in_database)
  end

  def preserve_personal_membership
    return unless will_save_change_to_group_id? || will_save_change_to_user_id?

    errors.add(:base, :personal_membership_required)
  end

  def prevent_personal_membership_removal
    errors.add(:base, :personal_membership_required)
    throw :abort
  end
end
