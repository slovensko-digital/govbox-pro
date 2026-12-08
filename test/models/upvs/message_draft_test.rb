require "test_helper"

class Upvs::MessageDraftTest < ActiveSupport::TestCase
  test "is not submittable when its objects do not fit into the 50 MB UPVS message in base64" do
    message_draft = messages(:ssd_main_general_draft_two)
    assert message_draft.submittable?

    add_attachment(message_draft, 38.megabytes)

    assert_not message_draft.submittable?
    assert_includes message_draft.not_submittable_errors, "Správa je príliš veľká, prílohy môžu mať spolu najviac približne 37 MB"
  end

  test "stays submittable when its objects fit into the 50 MB UPVS message in base64" do
    message_draft = messages(:ssd_main_general_draft_two)

    add_attachment(message_draft, 37.megabytes)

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
