require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "before_save callback normalizes saml_identifier attribute" do
    user = User.find_or_create_by(tenant: Tenant.first, name: 'New user', email: 'new_user@slovensko.digital', saml_identifier: '')

    assert_nil user.saml_identifier
  end

  test "destroying a user destroys their draft and author tags" do
    user = users(:solver_other)
    draft_tag = user.draft_tag
    author_tag = user.author_tag

    user.destroy

    assert_not Tag.exists?(draft_tag.id)
    assert_not Tag.exists?(author_tag.id)
  end
end
