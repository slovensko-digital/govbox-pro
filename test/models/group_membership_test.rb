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

  test "removing a signer through the user's groups also removes the signature request tag" do
    user = users(:ssd_signer)
    assert user.signature_requested_from_tag

    user.groups.delete(groups(:ssd_signers))

    assert_nil user.signature_requested_from_tag
    assert user.signed_by_tag
  end

  test "an ordinary membership cannot move into a personal group" do
    membership = group_memberships(:ssd_basic_all)

    assert_not membership.update(group: groups(:ssd_basic_two_user))
    assert_equal groups(:ssd_all), membership.reload.group
  end

  test "validating an unchanged membership reuses the loaded group" do
    membership = groups(:ssd_all).group_memberships.find_by!(user: users(:basic))

    assert_no_queries { assert membership.valid? }
  end

  test "discarding an unsaved membership does not remove a persisted member" do
    group = groups(:ssd_basic_user)
    membership = group.group_memberships.build(user: users(:basic_two))

    assert membership.destroy
    assert_equal [users(:basic)], group.users.reload
  end

  test "discarding an unsaved signer membership keeps the existing signature request tag" do
    user = users(:ssd_signer)
    membership = groups(:ssd_signers).group_memberships.build(user: user)

    assert_no_difference "SignatureRequestedFromTag.count" do
      membership.destroy!
    end
  end

  test "removing a signer uses the saved user even after an unsaved reassignment" do
    membership = group_memberships(:ssd_signers_ssd_signer)
    membership.user = users(:ssd_signer2)
    membership.destroy!

    assert_nil users(:ssd_signer).signature_requested_from_tag
    assert users(:ssd_signer2).signature_requested_from_tag
  end
end
