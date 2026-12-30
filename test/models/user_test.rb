require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "before_save callback normalizes saml_identifier attribute" do
    user = User.find_or_create_by(tenant: Tenant.first, name: 'New user', email: 'new_user@slovensko.digital', saml_identifier: '')

    assert_nil user.saml_identifier
  end

  test "creating a user creates exactly one personal group with the user as its only member" do
    user = User.create!(tenant: tenants(:ssd), name: "Fresh user", email: "fresh_user@slovensko.digital")

    assert_instance_of UserGroup, user.reload.user_group
    assert_equal [user], user.user_group.users.to_a
  end

  test "groups loaded before account creation cannot bypass the membership guard" do
    user = tenants(:ssd).users.build(name: "New user", email: "new@example.org")
    user.groups.load
    user.user_groups.load
    user.group_memberships.load
    user.save!

    personal = user.tenant.user_groups.find_by!(name: user.name)
    expected = [personal.id, groups(:ssd_all).id].sort
    assert_no_queries do
      assert_equal expected, user.group_memberships.map(&:group_id).sort
      assert_equal personal, user.user_group
    end
    assert_equal expected, user.group_ids.sort

    assert_raises(ActiveRecord::ReadOnlyRecord) do
      user.update!(group_ids: [groups(:ssd_custom).id])
    end

    assert_equal expected, user.reload.group_ids.sort
  end

  test "user_group refuses to pick one of several personal groups" do
    user = users(:basic)
    GroupMembership.insert!({ user_id: user.id, group_id: groups(:ssd_basic_two_user).id })

    assert_raises(ActiveRecord::SoleRecordExceeded) { user.user_group }
  end

  test "user_group rejects a personal group shared with another user" do
    user = users(:basic)
    GroupMembership.insert!({ user_id: users(:basic_two).id, group_id: groups(:ssd_basic_user).id })

    assert_raises(ActiveRecord::SoleRecordExceeded) { user.user_group }
  end

  test "looking up preloaded personal groups does not query per signer" do
    signers = groups(:ssd_signers).users
    expected = groups(:ssd_signer_user, :ssd_signer_user2)

    assert_queries_count(3) do
      assert_equal expected.sort, signers.with_user_group.map(&:user_group).sort
    end
  end

  test "loading a signer also checks for members outside the signers group" do
    GroupMembership.insert!({ user_id: users(:basic).id, group_id: groups(:ssd_signer_user).id })

    assert_raises(ActiveRecord::SoleRecordExceeded) do
      groups(:ssd_signers).users.with_user_group.map(&:user_group)
    end
  end

  test "replacing groups without the personal group fails before changing permissions" do
    user = users(:admin)
    original_ids = user.group_ids

    assert_raises(ActiveRecord::ReadOnlyRecord) do
      user.update!(group_ids: [groups(:ssd_custom).id])
    end

    assert_equal original_ids.sort, user.reload.group_ids.sort
    user.update!(group_ids: original_ids - [groups(:ssd_admins).id])
    assert_not user.reload.admin?
  end

  test "destroying a signer removes their personal group and preserves the signers group" do
    user = users(:ssd_signer)
    group = user.user_group
    user.groups.load

    user.destroy!

    assert_not Group.exists?(group.id)
    assert_equal [users(:ssd_signer2)], groups(:ssd_signers).users
  end
end
