# frozen_string_literal: true

require "test_helper"

class UserGroupTest < ActiveSupport::TestCase
  test "a personal group's permissions can change while its membership stays fixed" do
    group = groups(:ssd_basic_user)

    assert_not group.memberships_changeable?
    assert group.update(can_manage_access_tags: true)
    assert users(:basic).can_manage_access_tags?
  end

  test "only the owner's personal group must retain access to their signing tag" do
    user = users(:ssd_signer)
    tag = user.signature_requested_from_tag

    assert tag.tag_groups.find_by!(group: user.user_group).restricted?
    assert_not tag.tag_groups.create!(group: groups(:ssd_signers)).restricted?
    assert_not tag.tag_groups.create!(group: users(:basic).user_group).restricted?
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

  test "an existing personal membership cannot be moved to a custom group" do
    membership = group_memberships(:ssd_basic_basic_user)

    assert_raises(ActiveRecord::ReadOnlyRecord) { membership.update!(group: groups(:ssd_custom)) }
    assert_equal groups(:ssd_basic_user), membership.reload.group
  end

  test "a personal membership cannot be transferred to another user" do
    membership = group_memberships(:ssd_basic_basic_user)

    assert membership.readonly?
    assert_not membership.update(user: users(:basic_two))
    assert_equal users(:basic), membership.reload.user
  end

  test "a personal membership cannot be removed on its own" do
    membership = group_memberships(:ssd_basic_basic_user)

    assert_raises(ActiveRecord::ReadOnlyRecord) { membership.destroy! }
    assert_equal groups(:ssd_basic_user), users(:basic).user_group
  end

  test "a personal group cannot lose its user through either association" do
    user = users(:basic)
    user.user_groups.load
    group = user.user_group
    group.users.load

    assert_raises(ActiveRecord::ReadOnlyRecord) { user.groups.delete(group) }
    assert_raises(ActiveRecord::ReadOnlyRecord) { user.user_groups.delete(group) }
    assert_raises(ActiveRecord::ReadOnlyRecord) { group.users.delete(user) }

    assert_equal [user], group.users
    assert_equal group, user.user_group
    assert_equal group, user.reload.user_group
  end

  test "a personal membership cannot be destroyed after assigning another group" do
    membership = group_memberships(:ssd_basic_basic_user)
    membership.group = groups(:ssd_custom)

    assert_raises(ActiveRecord::ReadOnlyRecord) { membership.destroy! }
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

  test "a personal group cannot be destroyed independently of its user" do
    assert_raises(ActiveRecord::ReadOnlyRecord) { groups(:ssd_basic_user).destroy! }
    assert_equal groups(:ssd_basic_user), users(:basic).user_group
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
