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

  test "destroy? returns true for admin removing a member from a non-personal group" do
    membership = group_memberships(:ssd_basic_all)

    assert Admin::GroupMembershipPolicy.new(@admin, membership).destroy?
  end
end
