require "test_helper"

class UserTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "before_save callback normalizes saml_identifier attribute" do
    user = User.find_or_create_by(tenant: Tenant.first, name: 'New user', email: 'new_user@slovensko.digital', saml_identifier: '')

    assert_nil user.saml_identifier
  end

  test "destroying a user destroys their draft and author tags without reindexing threads" do
    user = users(:solver_other)
    draft_tag = user.draft_tag
    author_tag = user.author_tag
    thread = message_threads(:solver_main_general_agenda)
    thread.assign_tag(draft_tag)
    thread.assign_tag(author_tag)

    assert_no_enqueued_jobs only: ReindexAndNotifyFilterSubscriptionsJob do
      user.destroy
    end

    assert_not Tag.exists?(draft_tag.id)
    assert_not Tag.exists?(author_tag.id)
  end
end
