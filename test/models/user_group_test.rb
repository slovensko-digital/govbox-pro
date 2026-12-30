# frozen_string_literal: true

require "test_helper"

class UserGroupTest < ActiveSupport::TestCase
  test "a personal group's permissions can change while its membership stays fixed" do
    group = groups(:ssd_basic_user)

    assert_not group.memberships_changeable?
    assert group.update(can_manage_access_tags: true)
    assert users(:basic).can_manage_access_tags?
  end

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

  test "a personal group cannot be created without its user" do
    group = tenants(:ssd).user_groups.build(name: "Empty group")

    assert_not group.save
    assert group.errors.of_kind?(:group_memberships, :wrong_length)
  end

  test "building another personal group through the user rejects the duplicate membership" do
    user = users(:basic)
    group = user.user_groups.build(tenant: user.tenant, name: "Another group")

    assert_not group.valid?
    assert group.group_memberships.any? { |membership| membership.errors.of_kind?(:user_id, :taken) }
  end

  test "the stored group type is read-only" do
    assert_raises(ActiveRecord::ReadonlyAttributeError) { groups(:ssd_basic_user).update!(type: "CustomGroup") }
    assert_raises(ActiveRecord::ReadonlyAttributeError) { groups(:ssd_signers).update!(type: "UserGroup") }
  end

  test "changing the Ruby class cannot convert a group to or from a personal group" do
    assert_raises(ActiveRecord::ReadonlyAttributeError) { groups(:ssd_basic_user).becomes!(CustomGroup) }
    assert_raises(ActiveRecord::ReadonlyAttributeError) { groups(:ssd_signers).becomes!(UserGroup) }
  end

  test "building a personal group through the base association requires a member" do
    group = tenants(:ssd).groups.build(name: "Empty group", type: "UserGroup")

    assert_not group.save
    assert group.errors.of_kind?(:group_memberships, :wrong_length)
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
