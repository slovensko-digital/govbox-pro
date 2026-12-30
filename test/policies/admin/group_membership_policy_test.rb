# frozen_string_literal: true

require "test_helper"

class Admin::GroupMembershipPolicyTest < ActiveSupport::TestCase
  setup do
    @admin = users(:admin)
    Current.tenant = @admin.tenant
  end

  teardown do
    Current.reset
  end

  test "create? returns true for admin adding a member to a custom group" do
    membership = GroupMembership.new(user: users(:basic), group: groups(:ssd_custom))

    assert Admin::GroupMembershipPolicy.new(@admin, membership).create?
  end

  test "create? returns false for a personal group" do
    membership = GroupMembership.new(user: users(:basic_two), group: groups(:ssd_basic_user))

    assert_not Admin::GroupMembershipPolicy.new(@admin, membership).create?
  end

  test "destroy? returns false for a personal group membership" do
    membership = group_memberships(:ssd_basic_basic_user)

    assert_not Admin::GroupMembershipPolicy.new(@admin, membership).destroy?
  end

  test "an admin can remove another admin but cannot remove themselves" do
    own = group_memberships(:ssd_admin_admin)
    another = own.group.group_memberships.create!(user: users(:basic))

    assert_not Admin::GroupMembershipPolicy.new(@admin, own).destroy?
    assert Admin::GroupMembershipPolicy.new(@admin, another).destroy?
  end

  test "the all-users group allows membership changes even though its settings are not editable" do
    membership = group_memberships(:ssd_basic_all)

    assert_not membership.group.editable?
    assert membership.group.memberships_changeable?
    assert Admin::GroupMembershipPolicy.new(@admin, membership).destroy?
  end
end
