require "test_helper"

class Upvs::MessageDraftTest < ActiveSupport::TestCase
  test "is not valid for submission when its objects have more than 34 MB together" do
    message_draft = messages(:ssd_main_general_draft_two)
    assert message_draft.valid?(:validate_data)

    add_attachment(message_draft, 35.megabytes)

    assert_not message_draft.valid?(:validate_data)
    assert_includes message_draft.errors[:base], "Správa je príliš veľká, prílohy môžu mať spolu najviac 34 MB"
    assert_not message_draft.submittable?
  end

  test "stays valid for submission when its objects have less than 34 MB together" do
    message_draft = messages(:ssd_main_general_draft_two)

    add_attachment(message_draft, 33.megabytes)

    assert message_draft.valid?(:validate_data)
  end

  test "stays valid for submission when its form has a text longer than 10 MB" do
    message_draft = messages(:ssd_main_general_draft_two)
    message_draft.form_object.message_object_datum.update!(
      blob: %(<GeneralAgenda xmlns="http://schemas.gov.sk/form/App.GeneralAgenda/1.9"><subject>predmet</subject><text>#{"a" * 11.megabytes}</text></GeneralAgenda>)
    )

    assert message_draft.valid?(:validate_data)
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
