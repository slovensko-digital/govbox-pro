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
class Group < ApplicationRecord
  include AuditableEvents

  belongs_to :tenant
  has_many :group_memberships, dependent: :destroy
  has_many :users, through: :group_memberships
  has_many :tag_groups, dependent: :destroy
  has_many :tags, through: :tag_groups
  has_many :box_groups, dependent: :destroy
  has_many :boxes, through: :box_groups

  EDITABLE_GROUP_TYPES = %w[AdminGroup SignerGroup CustomGroup]

  scope :editable, -> { where(type: EDITABLE_GROUP_TYPES) }

  validates_presence_of :name
  validates_uniqueness_of :name, scope: :tenant_id
  validates :can_manage_access_tags, inclusion: { in: [true, false] }

  def editable?
    type.in? EDITABLE_GROUP_TYPES
  end

  def memberships_editable?
    true
  end

  def single_user?
    false
  end

  def manage_access_tags_changeable?
    true
  end

  def system?
    !is_a?(CustomGroup)
  end

  def destroyable?
    !system?
  end

  def renamable?
    !system?
  end
end
