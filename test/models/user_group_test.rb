# frozen_string_literal: true

require "test_helper"

class UserGroupTest < ActiveSupport::TestCase
  test "rejects a second member of a personal group" do
    membership = groups(:ssd_basic_user).group_memberships.build(user: users(:basic_two))

    assert_not membership.save
    assert membership.errors.of_kind?(:group_id, :taken)
  end

  test "rejects a second personal group of the same user" do
    user = users(:basic)
    group = user.tenant.user_groups.build(name: "Second personal group", users: [user])

    assert_not group.save
    assert group.group_memberships.sole.errors.of_kind?(:user_id, :taken)
  end

  test "an existing personal membership cannot be moved to a custom group" do
    membership = group_memberships(:ssd_basic_basic_user)

    assert_not membership.update(group: groups(:ssd_custom))
    assert_equal groups(:ssd_basic_user), membership.reload.group
  end

  test "a personal membership cannot be removed on its own" do
    membership = group_memberships(:ssd_basic_basic_user)

    assert_not membership.destroy
    assert_equal groups(:ssd_basic_user), users(:basic).user_group
  end

  test "a personal group cannot lose its user through either association" do
    user = users(:basic)
    user.user_groups.load
    group = user.user_group
    group.users.load

    assert_raises(ActiveRecord::DeleteRestrictionError) { user.groups.delete(group) }
    assert_raises(ActiveRecord::DeleteRestrictionError) { user.user_groups.delete(group) }
    assert_raises(ActiveRecord::DeleteRestrictionError) { group.users.delete(user) }

    assert_equal [user], group.users
    assert_equal group, user.user_group
    assert_equal group, user.reload.user_group
  end

  test "a personal membership cannot be destroyed after assigning another group" do
    membership = group_memberships(:ssd_basic_basic_user)
    membership.group = groups(:ssd_custom)

    assert_not membership.destroy
  end

  test "a personal group cannot be created without its user" do
    group = tenants(:ssd).user_groups.build(name: "Empty group")

    assert_not group.save
    assert group.errors.of_kind?(:users, :wrong_length)
  end

  test "a personal group cannot be destroyed independently of its user" do
    assert_not groups(:ssd_basic_user).destroy
    assert_equal groups(:ssd_basic_user), users(:basic).user_group
  end

  test "groups cannot be converted to or from personal groups" do
    assert_not groups(:ssd_basic_user).update(type: "CustomGroup")
    assert_not groups(:ssd_signers).update(type: "UserGroup")
  end

  test "assigning the personal group type after initialization cannot create an empty group" do
    group = tenants(:ssd).groups.build(name: "Empty group")
    group.type = "UserGroup"

    assert_not group.save
    assert group.errors.of_kind?(:type, :invalid)
  end

  test "a personal group cannot autosave a new user who would receive another group" do
    tenant = tenants(:ssd)
    user = tenant.users.build(name: "New member", email: "member@example.org")
    group = tenant.user_groups.build(name: "Extra group", users: [user])

    assert_not group.save
    assert_not user.persisted?
    assert group.group_memberships.sole.errors.of_kind?(:user_id, :blank)
  end
end
