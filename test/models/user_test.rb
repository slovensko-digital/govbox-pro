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

  test "looking up preloaded personal groups does not query per signer" do
    signers = groups(:ssd_signers).users.preload(:user_groups).load
    expected = groups(:ssd_signer_user, :ssd_signer_user2)

    assert_no_queries do
      assert_equal expected.sort, signers.map(&:user_group).sort
    end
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
