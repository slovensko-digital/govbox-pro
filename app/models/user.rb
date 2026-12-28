# frozen_string_literal: true

# == Schema Information
#
# Table name: users
#
#  id                           :bigint           not null, primary key
#  email                        :string
#  is_site_admin                :boolean          default(FALSE), not null
#  name                         :string           not null
#  notifications_last_opened_at :datetime
#  notifications_opened         :boolean          default(FALSE), not null
#  notifications_reset_at       :datetime
#  saml_identifier              :string
#  created_at                   :datetime         not null
#  updated_at                   :datetime         not null
#  tenant_id                    :bigint
#
class User < ApplicationRecord
  include AuditableEvents

  belongs_to :tenant

  has_one :draft_tag, foreign_key: :owner_id
  has_one :author_tag, foreign_key: :owner_id
  has_many :group_memberships, dependent: :destroy
  has_many :groups, through: :group_memberships, before_remove: :preserve_user_group
  has_many :user_groups, -> { where(type: "UserGroup").includes(:group_memberships) },
           through: :group_memberships, source: :group, before_remove: :preserve_user_group
  has_many :own_tags, class_name: 'Tag', inverse_of: :owner, foreign_key: :owner_id, dependent: :nullify
  has_many :message_drafts, foreign_key: :author_id, dependent: :destroy
  has_many :messages, foreign_key: :author_id, dependent: :nullify
  has_many :automation_rules, class_name: 'Automation::Rule', dependent: :nullify
  has_many :filters, foreign_key: :author_id, dependent: :nullify
  has_many :filter_subscriptions, dependent: :destroy
  has_many :notifications, dependent: :destroy
  has_one :sticky_note, dependent: :destroy
  has_many :exports, dependent: :destroy
  has_many :identities, dependent: :destroy
  has_many :api_connections, foreign_key: :owner_id, dependent: :destroy

  validates :name, presence: true
  validates :email, uniqueness: { case_sensitive: false }, allow_nil: true
  validates :email, presence: true, unless: -> { saml_identifier.present? }
  validates_uniqueness_of :name, :email, scope: :tenant_id, case_sensitive: false, allow_nil: true
  validates_uniqueness_of :saml_identifier, case_sensitive: false, allow_nil: true

  around_destroy :destroy_user_group, prepend: true
  after_create :handle_default_settings
  after_update :broadcast_badge_update

  normalizes :saml_identifier, with: -> (saml_identifier) { saml_identifier.presence }

  def site_admin?
    is_site_admin
  end

  def admin?
    groups.exists?(type: "AdminGroup")
  end

  def user_group
    user_groups.sole.tap { |group| group.group_memberships.sole }
  end

  def accessible_tags
    Tag.where(
      TagGroup.select(1)
              .joins(:group_memberships)
              .where("tag_groups.tag_id = tags.id")
              .where(group_memberships: { user_id: id })
              .arel.exists
    )
  end

  def can_manage_access_tags?
    groups.exists?(can_manage_access_tags: true)
  end

  def accessible_boxes
    return tenant.boxes.all if groups.where(all_boxes_permission: true).exists?

    Box.where(
      BoxGroup.select(1)
                      .joins(:group_memberships)
                      .where("box_groups.box_id = boxes.id")
                      .where(group_memberships: { user_id: id })
                      .arel.exists
    )
  end

  def signer?
    groups.exists?(id: tenant.signer_group)
  end

  def signed_by_tag
    tenant.signed_by_tags.find_tag_containing_group(user_group)
  end

  def signature_requested_from_tag
    tenant.signature_requested_from_tags.find_tag_containing_group(user_group)
  end

  def update_notifications_retention
    attrs = { notifications_opened: true }

    if notifications_reset_at.blank?
      attrs[:notifications_reset_at] = 5.minutes.from_now
    elsif notifications_reset_at < Time.current
      attrs[:notifications_last_opened_at] = notifications_reset_at
      attrs[:notifications_reset_at] = 5.minutes.from_now
    end

    update(attrs)
  end

  private

  def preserve_user_group(group)
    raise ActiveRecord::DeleteRestrictionError, :user_group if group.is_a?(UserGroup)
  end

  def destroy_user_group
    group = user_group
    yield
    group.reload.destroy! if destroyed?
  end

  def handle_default_settings
    user_group = tenant.user_groups.create!(name: name, users: [self])
    group_memberships.create!(group: tenant.all_group)

    draft_tag = tenant.tags.create(
      owner: self,
      name: "Drafts-#{name}",
      type: "DraftTag",
      visible: false
    )
    draft_tag.mark_readable_by_groups([user_group])

    author_tag = tenant.tags.create(
      owner: self,
      name: "Author-#{name}",
      type: "AuthorTag",
      visible: false
    )
    author_tag.mark_readable_by_groups([user_group])
  end

  def broadcast_badge_update
    Turbo::StreamsChannel.broadcast_update_to(
      self,
      target: "notification_badge",
      partial: "notifications/badge",
      locals: { user: self }
    )
  end
end
