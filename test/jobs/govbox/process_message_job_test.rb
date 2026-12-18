require "test_helper"

class Govbox::ProcessMessageJobTest < ActiveJob::TestCase
  test "does not collapse outbox message if only technical messages received" do
    govbox_message = govbox_messages(:ssd_outbox)

    Govbox::ProcessMessageJob.new.perform(govbox_message)

    message = Message.find_by(uuid: govbox_message.message_id)

    assert_equal message.reload.collapsed?, false
  end

  test "collapses outbox message after new non-technical referring message received" do
    outbox_govbox_message = govbox_messages(:ssd_outbox)
    Govbox::ProcessMessageJob.new.perform(outbox_govbox_message)

    outbox_message = Message.find_by(uuid: outbox_govbox_message.message_id)
    assert_equal outbox_message.reload.collapsed?, false

    inbox_govbox_message = govbox_messages(:ssd_referring_to_outbox_message)
    inbox_govbox_message.update!(correlation_id: outbox_govbox_message.correlation_id)
    Govbox::ProcessMessageJob.new.perform(inbox_govbox_message)

    assert outbox_message.reload.collapsed?
  end

  test "collapses outbox message if non-technical referring message previously received" do
    inbox_govbox_message = govbox_messages(:ssd_referring_to_outbox_message)
    Govbox::ProcessMessageJob.new.perform(inbox_govbox_message)

    outbox_govbox_message = govbox_messages(:ssd_outbox)
    Govbox::ProcessMessageJob.new.perform(outbox_govbox_message)

    outbox_message = Message.find_by(uuid: outbox_govbox_message.message_id)

    assert outbox_message.reload.collapsed?
  end

  test "successfully processes a delivery notification" do
    inbox_govbox_message = govbox_messages(:solver_delivery_notification)
    Govbox::ProcessMessageJob.new.perform(inbox_govbox_message)

    message = Message.find_by_uuid(inbox_govbox_message.payload["message_id"])

    assert message
  end

  test "removes the contents from the payload after processing" do
    govbox_message = govbox_messages(:ssd_outbox)
    expected = Govbox::Message.without_content(govbox_message.payload)

    Govbox::ProcessMessageJob.new.perform(govbox_message)

    assert_equal expected, govbox_message.reload.payload
  end

  test "removes the contents from the payload of a message processed before" do
    govbox_message = govbox_messages(:ssd_outbox)
    raw_payload = govbox_message.payload
    Govbox::ProcessMessageJob.new.perform(govbox_message)
    govbox_message.update_columns(payload: raw_payload)

    Govbox::ProcessMessageJob.new.perform(govbox_message)

    assert_nil govbox_message.reload.payload["objects"].first["content"]
  end

  test "keeps the contents in the payload when processing fails" do
    govbox_message = govbox_messages(:ssd_outbox)

    Govbox::Message.stub :create_message_with_thread!, ->(*) { raise "processing failed" } do
      assert_raises(RuntimeError) { Govbox::ProcessMessageJob.new.perform(govbox_message) }
    end

    assert_equal "MyContent", govbox_message.reload.payload["objects"].first["content"]
  end

  test "keeps the processed message when removing the contents fails" do
    govbox_message = govbox_messages(:ssd_outbox)

    govbox_message.stub :strip_content!, -> { raise ActiveRecord::StatementInvalid, "statement timeout" } do
      assert_raises(ActiveRecord::StatementInvalid) { Govbox::ProcessMessageJob.new.perform(govbox_message) }
    end

    assert Message.not_drafts.find_by(uuid: govbox_message.message_id)
  end
end
