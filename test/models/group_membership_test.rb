require "test_helper"

class GroupMembershipTest < ActiveSupport::TestCase
  test "creates signature tags for a user if a group is the signers group" do
    user = users(:basic)
    signers_group = groups(:ssd_signers)

    GroupMembership.create!(user: user, group: signers_group)

    user.reload
    assert user.signature_requested_from_tag
    assert_equal user.signature_requested_from_tag.groups, [user.user_group]
    assert user.signed_by_tag
    assert_equal user.signed_by_tag.groups, [user.user_group]
  end

  test "handles creation signature tags properly if some signing already exists" do
    tenant = tenants(:ssd)
    user = users(:basic)
    signers_group = groups(:ssd_signers)

    SignedByTag.create!(name: "something", groups: [user.user_group], tenant: tenant)
    SignatureRequestedFromTag.create!(name: "Na podpis: #{user.name}", tenant: tenant)

    GroupMembership.create!(user: user, group: signers_group)

    user.reload

    assert user.signature_requested_from_tag
    assert_equal user.signature_requested_from_tag.name, "Na podpis: Basic user"
    assert_equal user.signature_requested_from_tag.groups, [user.user_group]

    assert user.signed_by_tag
    assert_equal user.signed_by_tag.name, "Podpísané: Basic user"
    assert_equal user.signed_by_tag.groups, [user.user_group]
  end

  test "destroys signature_requested_from tags but keeps signed_by tags for a user if a group is the signers group" do
    user = users(:basic)
    signers_group = groups(:ssd_signers)

    membership = GroupMembership.create!(user: user, group: signers_group)
    membership.destroy

    user.reload

    assert_nil user.signature_requested_from_tag
    assert user.signed_by_tag
  end

  test "a custom group can have multiple members with personal groups" do
    group = groups(:ssd_custom)
    members = users(:basic, :basic_two)
    group.users << members

    assert_equal members.sort, group.users.reload.sort
    group.users.delete(users(:basic))
    assert_equal [users(:basic_two)], group.users.reload
  end

  test "an ordinary membership cannot move into a personal group" do
    membership = group_memberships(:ssd_basic_all)

    assert_not membership.update(group: groups(:ssd_basic_two_user))
    assert_equal groups(:ssd_all), membership.reload.group
  end

  test "a personal group membership cannot move to another group" do
    membership = group_memberships(:ssd_basic_basic_user)

    assert_not membership.update(group: groups(:ssd_custom))
    assert membership.errors.of_kind?(:group_id, :immutable)
    assert_equal groups(:ssd_basic_user), membership.reload.group
  end

  test "a personal group membership cannot be reassigned to another user" do
    membership = group_memberships(:ssd_basic_basic_user)
    group_memberships(:ssd_basic_two_basic_two_user).destroy

    assert_not membership.update(user: users(:basic_two))
    assert membership.errors.of_kind?(:user_id, :immutable)
    assert_equal users(:basic), membership.reload.user
  end

  test "an ordinary membership can move to another group" do
    membership = group_memberships(:ssd_basic_all)

    assert membership.update(group: groups(:ssd_custom))
    assert_equal groups(:ssd_custom), membership.reload.group
  end

  test "an ordinary membership can be reassigned to another user" do
    membership = GroupMembership.create!(user: users(:basic), group: groups(:ssd_custom))

    assert membership.update(user: users(:basic_two))
    assert_equal users(:basic_two), membership.reload.user
  end

  test "an unchanged personal group membership stays valid" do
    assert group_memberships(:ssd_basic_basic_user).valid?
  end

  test "validating an unchanged membership reuses the loaded group" do
    membership = groups(:ssd_all).group_memberships.find_by!(user: users(:basic))

    assert_no_queries { assert membership.valid? }
  end

end
