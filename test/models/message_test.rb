require "test_helper"

class MessageTest < ActiveSupport::TestCase
  test "Automatically sets html_visualization after form object data created" do
    message = messages(:ssd_main_general_four)

    form = message.objects.create(
      name: 'form',
      mimetype: 'application/xml',
      object_type: 'FORM'
    )
    MessageObjectDatum.create(
      message_object: form,
      blob: '<GeneralAgenda xmlns="http://schemas.gov.sk/form/App.GeneralAgenda/1.9" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"><subject>predmet</subject><text>text</text></GeneralAgenda>'
    )

    assert message.html_visualization.present?
  end

  test "add_cascade_tag method should add tag to message and message thread" do
    message = messages(:ssd_main_general_one)
    tag = tags(:ssd_finance)

    message.add_cascading_tag(tag)

    assert message.tags.include?(tag)
    assert message.thread.tags.include?(tag)
  end

  test "remove_cascade_tag method should delete tag from message and also message thread if no more messages with the tag" do
    message = messages(:ssd_main_general_one)
    tag = tags(:ssd_finance)

    message.add_cascading_tag(tag)

    assert message.tags.include?(tag)
    assert message.thread.tags.include?(tag)

    message.remove_cascading_tag(tag)

    assert_not message.tags.include?(tag)
    assert_not message.thread.tags.include?(tag)
  end

  test "remove_cascade_tag method should delete tag from message and keep it on message thread if more messages with the tag" do
    message = messages(:ssd_main_general_one)
    tag = tags(:ssd_external)

    message.remove_cascading_tag(tag)

    assert_not message.tags.include?(tag)
    assert message.thread.tags.include?(tag)
  end

  test "reply to message should create a valid draft" do
    message = messages(:ssd_main_general_one)
    user = users(:basic)

    reply = MessageTemplate.reply_template.create_message_reply(original_message: message, author: user)

    assert_equal reply.sender_name, message.recipient_name
    assert_equal reply.recipient_name, message.sender_name
    assert_equal reply.message_thread_id, message.message_thread_id
    assert_match message.title, reply.title
    assert_match "Odpoveď", reply.title
    assert_equal reply.type, "Upvs::MessageDraft"
    assert_equal reply.author_id, user.id
    assert_not reply.collapsed
  end

  test "delivered_between includes messages within range" do
    thread = message_threads(:fs_accountants_thread1)
    msg = messages(:fs_accountants_thread1_outbox_message)
    from = msg.delivered_at.to_date - 1.day
    to   = msg.delivered_at.to_date + 1.day
    assert_includes thread.messages.delivered_between(from, to), msg
  end

  test "delivered_between excludes messages before range" do
    thread = message_threads(:fs_accountants_thread1)
    msg = messages(:fs_accountants_thread1_outbox_message)
    from = msg.delivered_at.to_date + 1.day
    to   = msg.delivered_at.to_date + 2.days
    assert_not_includes thread.messages.delivered_between(from, to), msg
  end

  test "delivered_between excludes messages after range" do
    thread = message_threads(:fs_accountants_thread1)
    msg = messages(:fs_accountants_thread1_outbox_message)
    from = msg.delivered_at.to_date - 2.days
    to   = msg.delivered_at.to_date - 1.day
    assert_not_includes thread.messages.delivered_between(from, to), msg
  end

  test "delivered_between includes message exactly at beginning_of_day boundary" do
    thread = message_threads(:fs_accountants_thread1)
    msg = messages(:fs_accountants_thread1_outbox_message)
    date = msg.delivered_at.to_date
    msg.update_column(:delivered_at, date.beginning_of_day)
    assert_includes thread.messages.delivered_between(date, date), msg
  end

  test "delivered_between includes message exactly at end_of_day boundary" do
    thread = message_threads(:fs_accountants_thread1)
    msg = messages(:fs_accountants_thread1_outbox_message)
    date = msg.delivered_at.to_date
    msg.update_column(:delivered_at, date.end_of_day)
    assert_includes thread.messages.delivered_between(date, date), msg
  end

  test "#export_summary returns correct summary data" do
    message = messages(:fs_accountants_dphv21)

    expected_summary = {
      message_thread_id: message.message_thread_id,
      thread_title: message.thread.title,
      title: "FS podanie",
      box: "Accountants main FS",
      delivered_at: message.delivered_at,
      tags: [],
      outbox: true,
      dph_r33: "16002.44",
      dph_r35: "",
      fs_message_id: "12345678/2025",
      fs_status: "Prijaté a potvrdené",
      fs_submitting_subject: "GO FS subjekt",
      fs_period: "Q22025",
      correlation_id: "0d71fc24-05d3-4938-80e4-05bdc3be19fa"
    }

    assert_equal expected_summary, message.export_summary
  end

  test "a message ZIP keeps its originals when a PDF of it cannot be made" do
    object = message_objects(:fs_accountants_dphv21_form)
    answers = [ nil, ->(**) { raise Fs::Api::PdfVisualizationUnavailable, "busy" }, ->(**) { raise Fs::Api::PdfVisualizationTooLarge, "596 kB" } ]

    answers.each { |pdf| assert_equal [ "originaly/#{object.name}", "chybajuce-pdf.txt" ], message_export_entries(object, pdf: pdf).keys }
  end

  test "a message ZIP lists the PDFs it is missing" do
    object = message_objects(:fs_accountants_dphv21_form)

    note = message_export_entries(object, pdf: ->(**) { raise Fs::Api::PdfVisualizationTooLarge, "596 kB" })["chybajuce-pdf.txt"]
    assert_equal "Tieto PDF sa nepodarilo pripraviť, v ZIP sú len ich originály:\n- #{MessageObjectHelper.pdf_name(object)}\n", note
  end

  test "a message ZIP whose PDFs were all made has no note about missing PDFs" do
    object = message_objects(:fs_accountants_dphv21_form)

    entries = message_export_entries(object, pdf: "%PDF-ok")
    assert_equal 2, entries.size
    assert_not_includes entries.keys, "chybajuce-pdf.txt"
  end

  private

  def message_export_entries(object, pdf:)
    zip = object.stub(:nested_message_objects, []) do
      object.stub(:downloadable_as_pdf?, true) do
        object.stub(:prepare_pdf_visualization, pdf) do
          object.message.stub(:objects, [ object ]) { object.message.prepare_message_export }
        end
      end
    end

    entries = {}
    Zip::InputStream.open(StringIO.new(zip)) { |stream| while (entry = stream.get_next_entry) do entries[entry.name] = stream.read.force_encoding("UTF-8") end }
    entries
  end
end
