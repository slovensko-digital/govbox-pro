require "test_helper"

class Upvs::MessageDraftTest < ActiveSupport::TestCase
  test "is not submittable when its objects have more than 34 MB together" do
    message_draft = messages(:ssd_main_general_draft_two)
    assert message_draft.submittable?

    add_attachment(message_draft, 35.megabytes)

    assert_not message_draft.submittable?
    assert_includes message_draft.not_submittable_errors, "Správa je príliš veľká, prílohy môžu mať spolu najviac 34 MB"
  end

  test "stays submittable when its objects have less than 34 MB together" do
    message_draft = messages(:ssd_main_general_draft_two)

    add_attachment(message_draft, 33.megabytes)

    assert message_draft.submittable?
  end

  private

  def add_attachment(message_draft, size)
    message_draft.objects.create!(
      name: "scan.pdf",
      mimetype: "application/pdf",
      object_type: "ATTACHMENT",
      message_object_datum: MessageObjectDatum.new(blob: "a" * size)
    )
    message_draft.objects.reset
  end
end
