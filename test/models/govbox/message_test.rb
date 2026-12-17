require "test_helper"

class Govbox::MessageTest < ActiveSupport::TestCase
  test "#create_message_with_thread! should create message, its objects and not visible tag" do
    govbox_message = govbox_messages(:one)

    Govbox::Message.create_message_with_thread!(govbox_message)

    message = Message.last

    assert_equal message.title, "MySubject"
    assert_equal message.sender_name, "MySender"
    assert_equal message.recipient_name, "MyRecipient"
    assert_equal message.html_visualization, "general text"

    assert_equal message.objects.count, 1
    assert_equal message.objects.first.name, "MyName"
    assert_equal message.objects.first.mimetype, "MyMimeType"
    assert_equal message.objects.first.is_signed, true
    assert_equal message.objects.first.object_type, "MyClass"

    assert_equal message.objects.first.message_object_datum.blob, "MyContent"

    assert_equal 1, message.tags.count
    assert_equal "slovensko.sk:#{govbox_message.folder.name}", message.tags.first.name
    assert_equal "slovensko.sk:#{govbox_message.folder.name}", message.tags.first.external_name
    assert_not message.tags.first.visible
    assert_equal 1, message.thread.tags.simple.count
    assert_equal message.tags.first, message.thread.tags.simple.first
  end

  test "#create_message_with_thread! migrates tags and author from associated MessageDraft" do
    govbox_message = govbox_messages(:ssd_general_created_from_draft)

    draft = Upvs::MessageDraft.find_by(uuid: govbox_message.message_id)

    Govbox::Message.create_message_with_thread!(govbox_message)

    message = Message.last

    # Author copied to Message
    assert_equal draft.author, message.author, "Author should be copied from draft to message"

    # Author tag copied to Message and MessageThread
    assert message.tags.include?(draft.author.author_tag), "Author tag should be preserved on message"
    assert message.thread.tags.include?(draft.author.author_tag), "Author tag should be preserved on thread"

    # Simple and Signed tags copied to MessageThread
    assert ['Finance', 'Podpísané', 'Podpísané: Signer user'].map { |tag_name| message.thread.tags.include?(tag_name) }

    # No SignatureRequested, Submiited tags copied to MessageThread
    assert message.thread.tags.where(type: ['SignatureRequestedTag', 'SignatureRequestedFromTag', 'Submitted']).none?

    # Signed tags copied to MessageObjects
    assert message.objects.find_by(name: 'Attachment2').tags.include?(tags(:ssd_signer_user_signed))

    # No SignatureRequested tags copied to MessageObjects
    assert message.form_object.tags.where(type: ['SignatureRequestedTag', 'SignatureRequestedFromTag']).none?
  end

  test "#create_message_with_thread! should take name from box as recipient_name if no recipient_name in govbox message" do
    govbox_message = govbox_messages(:ssd_without_recipient_name)

    Govbox::Message.create_message_with_thread!(govbox_message)

    message = Message.last

    assert_equal message.title, "Všeobecná Agenda - Rozhodnutie ..."
    assert_equal message.sender_name, "MySender"
    assert_equal message.recipient_name, "SSD main"
  end

  test "#create_message_with_thread! should handle adding inbox tag to thread" do
    application_message = Govbox::Message.create_message_with_thread!(govbox_messages(:ssd_egov_application))

    message_thread = application_message.thread

    # Inbox tag not added when outbox message processed
    assert_not message_thread.tags.include?(tags(:ssd_inbox))

    posting_confirmation_message = Govbox::Message.create_message_with_thread!(govbox_messages(:ssd_posting_confirmation))
    # Inbox tag not added when insignificant inbox message processed
    assert_not message_thread.tags.include?(tags(:ssd_inbox))

    delivery_report_message = Govbox::Message.create_message_with_thread!(govbox_messages(:ssd_delivery_report))
    # Inbox tag not added when another insignificant inbox message processed
    assert_not message_thread.tags.include?(tags(:ssd_inbox))

    # Outbox or insignificant messages are automatically marked read
    assert_predicate application_message.reload, :read?
    assert_predicate posting_confirmation_message.reload, :read?
    assert_predicate delivery_report_message.reload, :read?

    egov_document_message = Govbox::Message.create_message_with_thread!(govbox_messages(:ssd_egov_document))
    # Inbox tag is added when significant inbox message processed
    assert message_thread.tags.include?(tags(:ssd_inbox))

    # Significant inbox messages is marked unread
    assert_not egov_document_message.reload.read?
  end

  test "#create_message_with_thread! should include general agenda subject in message title" do
    govbox_message = govbox_messages(:ssd_general_agenda)

    Govbox::Message.create_message_with_thread!(govbox_message)

    message = Message.last

    assert_equal message.title, "Všeobecná Agenda - Rozhodnutie ..."
  end

  test "#create_message_with_thread! should not create new tag if already exists" do
    govbox_message = govbox_messages(:one)

    tag = SimpleTag.create!(external_name: "slovensko.sk:#{govbox_message.folder.name}", name: "slovensko.sk:#{govbox_message.folder.name}", tenant: govbox_message.folder.box.tenant, visible: false)

    Govbox::Message.create_message_with_thread!(govbox_message)

    message = Message.last

    assert_equal 1, message.tags.count
    assert_equal tag, message.tags.first
    assert_equal 1, message.thread.tags.simple.count
    assert_equal tag, message.thread.tags.simple.first
  end

  test "#create_message_with_thread! should not duplicate message thread tags" do
    govbox_message1 = govbox_messages(:one)
    govbox_message2 = govbox_messages(:three)

    tag = SimpleTag.create!(external_name: "slovensko.sk:#{govbox_message1.folder.name}", name: "slovensko.sk:#{govbox_message1.folder.name}", tenant: govbox_message1.folder.box.tenant, visible: false)

    Govbox::Message.create_message_with_thread!(govbox_message1)
    message1 = Message.last

    Govbox::Message.create_message_with_thread!(govbox_message2)
    message2 = Message.last

    assert_equal tag, message1.tags.first
    assert_equal 1, message1.thread.tags.simple.count
    assert_equal tag, message1.thread.tags.simple.first

    assert_equal 1, message2.tags.simple.count
    assert_equal tag, message2.tags.simple.first
    assert_equal 1, message2.thread.tags.simple.count
    assert_equal tag, message2.thread.tags.simple.first
  end

  test "#create_message_with_thread! should not use delivery notification title for message thread title" do
    govbox_message = govbox_messages(:solver_delivery_notification)

    Govbox::Message.create_message_with_thread!(govbox_message)
    message = Message.last
    message_thread = MessageThread.last

    assert_not_equal message.title, message_thread.title
    assert_equal message.metadata["delivery_notification"]["consignment"]["subject"], message_thread.title
  end

  test "without_content keeps metadata and drops message contents" do
    payload = {
      "message_id" => "m1", "subject" => "S", "original_xml" => "<xml/>", "original_html" => "<p/>",
      "delivery_notification" => { "consignment" => { "message_id" => "c1" } },
      "objects" => [
        { "id" => "o1", "name" => "form.xml", "class" => "FORM", "content" => "PGZvcm0vPg==",
          "files" => [{ "name" => "a.pdf", "mime_type" => "application/pdf", "content_base64" => "JVBERi0=" }] },
        { "id" => "o2", "name" => "b.txt", "class" => "ATTACHMENT", "content" => "text" }
      ]
    }
    original = payload.deep_dup

    assert_equal({
      "message_id" => "m1", "subject" => "S",
      "delivery_notification" => { "consignment" => { "message_id" => "c1" } },
      "objects" => [
        { "id" => "o1", "name" => "form.xml", "class" => "FORM", "files" => [{ "name" => "a.pdf", "mime_type" => "application/pdf" }] },
        { "id" => "o2", "name" => "b.txt", "class" => "ATTACHMENT" }
      ]
    }, Govbox::Message.without_content(payload))
    assert_equal original, payload
  end

  test "without_content handles a payload without objects" do
    assert_equal({ "message_id" => "m1" }, Govbox::Message.without_content({ "message_id" => "m1", "original_html" => "<p/>" }))
    assert_equal({ "objects" => nil }, Govbox::Message.without_content({ "objects" => nil }))
  end

  test "strip_content! removes the contents from the payload and keeps its metadata" do
    govbox_message = govbox_messages(:one)
    expected = Govbox::Message.without_content(govbox_message.payload)

    govbox_message.strip_content!

    assert_equal expected, govbox_message.reload.payload
    assert_equal "MyName", govbox_message.payload["objects"].first["name"]
  end

  test "strip_content! does not write a payload without contents" do
    govbox_message = govbox_messages(:one)
    govbox_message.strip_content!

    govbox_message.stub :update_columns, ->(*) { flunk "payload written again" } do
      govbox_message.reload.strip_content!
    end
  end

  test "strip_content! leaves a payload it cannot read untouched" do
    govbox_message = govbox_messages(:one)
    raw = '{"message_id":"m1","message_id":"m2"}'
    Govbox::Message.where(id: govbox_message.id).update_all(["payload = ?", raw])

    assert_nil govbox_message.reload.payload
    assert_nothing_raised { govbox_message.strip_content! }
    assert_equal raw, Govbox::Message.where(id: govbox_message.id).pick(Arel.sql("payload::text AS raw_payload"))
  end

  test "processed includes a message with a delivered message in its box and ignores a draft with the same uuid" do
    govbox_message = govbox_messages(:ssd_outbox)
    assert_not_includes Govbox::Message.processed, govbox_message

    Govbox::ProcessMessageJob.new.perform(govbox_message)
    assert_includes Govbox::Message.processed, govbox_message

    Message.find_by(uuid: govbox_message.message_id).update_columns(type: "Upvs::MessageDraft")
    assert_not_includes Govbox::Message.processed, govbox_message
  end
end
