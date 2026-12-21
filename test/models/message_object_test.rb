require "test_helper"

class MessageObjectTest < ActiveSupport::TestCase
  setup do
    @user_one = users(:basic)
    @user_two = users(:basic_two)
    signers_group = groups(:ssd_signers)

    GroupMembership.create!(user: @user_one, group: signers_group)
    GroupMembership.create!(user: @user_two, group: signers_group)
  end

  test "add_signature_requested_from_user adds tag to the message_object and its thread along with general signature requests tag" do
    tenant = tenants(:ssd)
    object = message_objects(:ssd_main_general_one_attachment)

    assert_equal [], object.tags.reload
    assert_equal [], object.message.thread.tags.signing_tags.reload

    object.add_signature_requested_from_group(@user_one.user_group)
    assert_equal [@user_one.signature_requested_from_tag].to_set,
                 object.tags.reload.to_set
    assert_equal [@user_one.signature_requested_from_tag, tenant.signature_requested_tag!].to_set,
                 object.message.thread.tags.signing_tags.reload.to_set

    object.add_signature_requested_from_group(@user_one.user_group)
    assert_equal [@user_one.signature_requested_from_tag].to_set,
                 object.tags.reload.to_set
    assert_equal [@user_one.signature_requested_from_tag, tenant.signature_requested_tag!].to_set,
                 object.message.thread.tags.signing_tags.reload.to_set
  end

  test "add_signature_requested_from_user handles multiple signature tags properly" do
    tenant = tenants(:ssd)
    object = message_objects(:ssd_main_general_one_attachment)

    assert_equal [], object.tags.reload
    assert_equal [], object.message.thread.tags.signing_tags.reload

    object.add_signature_requested_from_group(@user_one.user_group)
    assert_equal [@user_one.signature_requested_from_tag].to_set,
                 object.tags.reload.to_set
    assert_equal [@user_one.signature_requested_from_tag, tenant.signature_requested_tag!].to_set,
                 object.message.thread.tags.signing_tags.reload.to_set

    object.add_signature_requested_from_group(@user_two.user_group)
    assert_equal [@user_one.signature_requested_from_tag, @user_two.signature_requested_from_tag].to_set,
                 object.tags.reload.to_set
    assert_equal [@user_one.signature_requested_from_tag, @user_two.signature_requested_from_tag, tenant.signature_requested_tag!].to_set,
                 object.message.thread.tags.signing_tags.reload.to_set
  end

  test "add_signature_requested_from_user does nothing when requested user has already signed the object" do
    tenant = tenants(:ssd)
    object = message_objects(:ssd_main_general_one_attachment)

    object.mark_signed_by_user(@user_one)

    assert_equal [@user_one.signed_by_tag].to_set,
                 object.tags.reload.to_set
    assert_equal [@user_one.signed_by_tag, tenant.signed_tag!].to_set,
                 object.message.thread.tags.signing_tags.reload.to_set

    object.add_signature_requested_from_group(@user_one.user_group)

    assert_equal [@user_one.signed_by_tag].to_set,
                 object.tags.reload.to_set
    assert_equal [@user_one.signed_by_tag, tenant.signed_tag!].to_set,
                 object.message.thread.tags.signing_tags.reload.to_set
  end

  test "remove_signature_requested_from_user removes user signature tag and tenant signature tag if there is no other users signature tag" do
    tenant = tenants(:ssd)
    object_1 = message_objects(:ssd_main_general_one_attachment)
    object_2 = message_objects(:ssd_main_general_two_form)

    user_1_signature_requested_tag = @user_one.signature_requested_from_tag
    user_2_signature_requested_tag = @user_two.signature_requested_from_tag

    object_1.add_signature_requested_from_group(@user_one.user_group)
    object_1.add_signature_requested_from_group(@user_two.user_group)
    object_2.add_signature_requested_from_group(@user_one.user_group)

    assert_equal [user_1_signature_requested_tag, user_2_signature_requested_tag].to_set,
                 object_1.tags.reload.to_set
    assert_equal [user_1_signature_requested_tag].to_set,
                 object_2.tags.reload.to_set
    assert_equal [user_1_signature_requested_tag, user_2_signature_requested_tag, tenant.signature_requested_tag!].to_set,
                 object_1.message.thread.tags.signing_tags.reload.to_set

    object_1.remove_signature_requested_from_group(@user_one.user_group)

    assert_equal [user_2_signature_requested_tag].to_set,
                 object_1.tags.reload.to_set
    assert_equal [user_1_signature_requested_tag].to_set,
                 object_2.tags.reload.to_set
    assert_equal [user_1_signature_requested_tag, user_2_signature_requested_tag, tenant.signature_requested_tag!].to_set,
                 object_1.message.thread.tags.signing_tags.reload.to_set

    object_2.remove_signature_requested_from_group(@user_one.user_group)

    assert_equal [user_2_signature_requested_tag].to_set,
                 object_1.tags.reload.to_set
    assert_equal [], object_2.tags.reload
    assert_equal [user_2_signature_requested_tag, tenant.signature_requested_tag!].to_set,
                 object_1.message.thread.tags.signing_tags.reload.to_set

    object_1.remove_signature_requested_from_group(@user_two.user_group)

    assert_equal [], object_1.tags.reload
    assert_equal [], object_2.tags.reload
    assert_equal [], object_1.message.thread.tags.signing_tags.reload
  end

  test "mark_signed_by_user removes user_signature_requested_tags and mark object and thread as signed if there is not other signature requested tag" do
    tenant = tenants(:ssd)
    object_1 = message_objects(:ssd_main_general_one_attachment)
    object_2 = message_objects(:ssd_main_general_two_form)

    object_1.add_signature_requested_from_group(@user_one.user_group)
    object_1.add_signature_requested_from_group(@user_two.user_group)
    object_2.add_signature_requested_from_group(@user_one.user_group)

    assert_equal [@user_one.signature_requested_from_tag, @user_two.signature_requested_from_tag].to_set,
                 object_1.tags.reload.to_set
    assert_equal [@user_one.signature_requested_from_tag].to_set,
                 object_2.tags.reload.to_set
    assert_equal [@user_one.signature_requested_from_tag, @user_two.signature_requested_from_tag, tenant.signature_requested_tag!].to_set,
                 object_1.message.thread.tags.signing_tags.reload.to_set

    object_1.mark_signed_by_user(@user_one)

    assert_equal [@user_one.signed_by_tag, @user_two.signature_requested_from_tag].to_set,
                 object_1.tags.reload.to_set
    assert_equal [@user_one.signature_requested_from_tag].to_set,
                 object_2.tags.reload.to_set
    assert_equal [@user_one.signature_requested_from_tag, @user_two.signature_requested_from_tag, tenant.signature_requested_tag!].to_set,
                 object_1.message.thread.tags.signing_tags.reload.to_set

    object_2.mark_signed_by_user(@user_one)

    assert_equal [@user_one.signed_by_tag, @user_two.signature_requested_from_tag].to_set,
                 object_1.tags.reload.to_set
    assert_equal [@user_one.signed_by_tag].to_set,
                 object_2.tags.reload.to_set
    assert_equal [@user_one.signed_by_tag, @user_two.signature_requested_from_tag, tenant.signature_requested_tag!].to_set,
                 object_1.message.thread.tags.signing_tags.reload.to_set

    object_1.mark_signed_by_user(@user_two)

    assert_equal [@user_one.signed_by_tag, @user_two.signed_by_tag].to_set,
                 object_1.tags.reload.to_set
    assert_equal [@user_one.signed_by_tag].to_set,
                 object_2.tags.reload.to_set
    assert_equal [@user_one.signed_by_tag, @user_two.signed_by_tag, tenant.signed_tag!].to_set,
                 object_1.message.thread.tags.signing_tags.reload.to_set
  end

  test "signature_requested_from is added and removed to fully signed thread" do
    tenant = tenants(:ssd)
    object_1 = message_objects(:ssd_main_general_one_attachment)
    object_2 = message_objects(:ssd_main_general_two_form)

    object_1.mark_signed_by_user(@user_one)
    object_2.mark_signed_by_user(@user_two)

    assert_equal [@user_one.signed_by_tag].to_set,
                 object_1.tags.reload.to_set
    assert_equal [@user_two.signed_by_tag].to_set,
                 object_2.tags.reload.to_set
    assert_equal [@user_one.signed_by_tag, @user_two.signed_by_tag, tenant.signed_tag!].to_set,
                 object_1.message.thread.tags.signing_tags.reload.to_set

    object_1.add_signature_requested_from_group(@user_two.user_group)
    assert_equal [@user_one.signed_by_tag, @user_two.signature_requested_from_tag].to_set,
                 object_1.tags.reload.to_set
    assert_equal [@user_two.signed_by_tag].to_set,
                 object_2.tags.reload.to_set
    assert_equal [@user_one.signed_by_tag, @user_two.signature_requested_from_tag, tenant.signature_requested_tag!].to_set,
                 object_1.message.thread.tags.signing_tags.reload.to_set

    object_1.remove_signature_requested_from_group(@user_two.user_group)
    assert_equal [@user_one.signed_by_tag].to_set,
                 object_1.tags.reload.to_set
    assert_equal [@user_two.signed_by_tag].to_set,
                 object_2.tags.reload.to_set
    assert_equal [@user_one.signed_by_tag, @user_two.signed_by_tag, tenant.signed_tag!].to_set,
                 object_1.message.thread.tags.signing_tags.reload.to_set
  end

  test "before_destroy callback deletes object related tags from message thread (if no more objects with the tag present)" do
    tenant = tenants(:ssd)
    signer = users(:basic_two)
    signed_by_tag = tags(:ssd_basic_user_signed)

    object = message_objects(:ssd_main_general_one_attachment)
    object.mark_signed_by_user(signer)

    assert object.tags.include?(signed_by_tag)
    assert object.message.thread.tags.include?(signed_by_tag)
    assert object.message.thread.tags.include?(tenant.signed_tag!)

    object.destroy

    assert_not object.message.thread.tags.reload.include?(signed_by_tag)
    assert_not object.message.thread.tags.include?(tenant.signed_tag!)
  end

  test "before_destroy callback deletes SignatureRequested Tag from message thread (if no more objects with SignatureRequestedFromTag present)" do
    message_object = message_objects(:ssd_main_draft_form)
    message_thread = message_object.message.thread

    message_object.destroy

    assert_equal false, message_thread.tags.reload.include?(message_thread.tenant.signature_requested_tag!)
  end

  test "before_destroy callback keeps object related tags for message thread (if another objects with the tag present in the message)" do
    tenant = tenants(:ssd)
    signer = users(:basic_two)
    signed_by_tag = tags(:ssd_basic_user_signed)

    attachment_object = message_objects(:ssd_main_general_draft_one_attachment)
    attachment_object.mark_signed_by_user(signer)

    assert attachment_object.tags.include?(signed_by_tag)
    assert attachment_object.message.thread.tags.include?(signed_by_tag)
    assert attachment_object.message.thread.tags.include?(tenant.signed_tag!)

    form_object = attachment_object.message.form_object
    form_object.mark_signed_by_user(signer)

    assert form_object.tags.include?(signed_by_tag)
    assert form_object.message.thread.tags.include?(signed_by_tag)

    attachment_object.destroy

    assert attachment_object.message.thread.tags.reload.include?(signed_by_tag)
    assert attachment_object.message.thread.tags.include?(tenant.signed_tag!)
  end

  test "before_destroy callback keeps object related tags for message thread (if objects with the tag present in another message in the thread)" do
    tenant = tenants(:ssd)
    signer = users(:basic_two)
    signed_by_tag = tags(:ssd_basic_user_signed)

    attachment_object = message_objects(:ssd_main_general_one_attachment)
    attachment_object.mark_signed_by_user(signer)

    assert attachment_object.tags.include?(signed_by_tag)
    assert attachment_object.message.thread.tags.include?(signed_by_tag)
    assert attachment_object.message.thread.tags.include?(tenant.signed_tag!)

    form_object = message_objects(:ssd_main_general_draft_two_form)
    form_object.mark_signed_by_user(signer)

    assert form_object.tags.include?(signed_by_tag)
    assert form_object.message.thread.tags.include?(signed_by_tag)

    attachment_object.destroy

    assert attachment_object.message.thread.tags.reload.include?(signed_by_tag)
    assert attachment_object.message.thread.tags.include?(tenant.signed_tag!)
  end

  test "before_destroy callback deletes SignatureRequested tag from message thread (if no more objects with requested signature present in the thread)" do
    signature_requested_tag = tags(:ssd_signature_requested)
    form_object = message_objects(:ssd_main_draft_to_be_signed4_draft_form)

    assert form_object.message.thread.tags.include?(signature_requested_tag)

    form_object.destroy

    assert_not form_object.message.thread.tags.reload.include?(signature_requested_tag)
  end

  test "update creates MessageObjectUpdated audit record" do
    message_object = message_objects(:ssd_main_general_one_attachment)

    Current.tenant = tenants(:ssd)
    Current.user = users(:basic)

    assert_difference "AuditLog::MessageObjectUpdated.count", 1 do
      message_object.update!(name: "Renamed attachment")
    end

    audit_record = AuditLog::MessageObjectUpdated.last
    assert_equal tenants(:ssd), audit_record.tenant
    assert_equal users(:basic), audit_record.actor
    assert_equal message_object.message.thread, audit_record.message_thread
    assert_equal ["MyString", "Renamed attachment"], audit_record.changeset["name"]
  ensure
    Current.reset
  end

  test "prepares PDF visualization" do
    skip('Test needs to be run in docker')

    message_object = message_objects(:ssd_main_fs_one_form)
    message_object.tenant.enable_feature(:fs_pdf_visualization, force: true)

    assert_not_equal nil, message_object.prepare_pdf_visualization
  end

  test "prepare_pdf_visualization asks the form for the visualization" do
    message_object = fs_message_object(pdf_supported: true, feature_enabled: true)

    fs_api = Minitest::Mock.new
    fs_api.expect :pdf_visualization, "%PDF-bytes", [message_object.message.form.identifier, message_object.unsigned_content], in_background: false

    FsEnvironment.fs_client.stub :api, ->(api_connection:) { fs_api } do
      assert_equal "%PDF-bytes", message_object.prepare_pdf_visualization
    end

    fs_api.verify
  end

  test "prepare_pdf_visualization does not fall back to the html visualization for an fs form" do
    message_object = fs_message_object(pdf_supported: true, feature_enabled: true)
    message_object.message.update!(html_visualization: "<p>stara vizualizacia</p>")

    fs_api = Minitest::Mock.new
    fs_api.expect :pdf_visualization, nil, [message_object.message.form.identifier, message_object.unsigned_content], in_background: false

    FsEnvironment.fs_client.stub :api, ->(api_connection:) { fs_api } do
      assert_nil message_object.prepare_pdf_visualization
    end

    fs_api.verify
  end

  test "prepare_pdf_visualization asks the form for the visualization of a signed form" do
    message_object = fs_message_object(pdf_supported: true, feature_enabled: true)
    xml_content = message_object.content
    message_object.update!(is_signed: true, mimetype: "application/vnd.etsi.asic-e+zip")
    message_object.nested_message_objects.create!(name: "form.xml", mimetype: "application/xml", content: xml_content)
    message_object.message.update!(html_visualization: "<p>stara vizualizacia</p>")

    fs_api = Minitest::Mock.new
    fs_api.expect :pdf_visualization, "%PDF-bytes", [message_object.message.form.identifier, xml_content], in_background: false

    FsEnvironment.fs_client.stub :api, ->(api_connection:) { fs_api } do
      assert message_object.downloadable_as_pdf?
      assert_equal "%PDF-bytes", message_object.prepare_pdf_visualization
    end

    fs_api.verify
  end

  test "prepare_pdf_visualization lets the caller tell a busy FS API from a form it cannot make" do
    message_object = fs_message_object(pdf_supported: true, feature_enabled: true)
    unavailable = Object.new
    def unavailable.pdf_visualization(*, **) = raise(Fs::Api::PdfVisualizationUnavailable, "busy")

    FsEnvironment.fs_client.stub :api, ->(api_connection:) { unavailable } do
      assert_raises(Fs::Api::PdfVisualizationUnavailable) { message_object.prepare_pdf_visualization }
      assert_raises(Fs::Api::PdfVisualizationUnavailable) { message_object.prepare_pdf_visualization(in_background: true) }
    end
  end

  test "an xml attachment of an FS form message is not sent to the FS API as the form" do
    form = fs_message_object(pdf_supported: true, feature_enabled: true)
    attachment = form.message.objects.build(name: "priloha.xml", mimetype: "application/xml", object_type: "ATTACHMENT",
                                            message_object_datum: MessageObjectDatum.new(blob: form.content))

    assert form.fs_pdf_visualization_supported?
    assert_not attachment.fs_pdf_visualization_supported?
  end

  test "prepare_pdf_visualization falls back to the html visualization without an fs form" do
    message_object = fs_message_object(pdf_supported: false, feature_enabled: true)
    message_object.message.update!(html_visualization: "<p>stara vizualizacia</p>")

    message_object.stub(:prepare_pdf_visualization_from_html, "%PDF-html") do
      assert_equal "%PDF-html", message_object.prepare_pdf_visualization
    end
  end

  test "downloadable_as_pdf? is true for xml fs message object with pdf_supported form" do
    message_object = fs_message_object(pdf_supported: true, feature_enabled: true)

    assert message_object.downloadable_as_pdf?
  end

  test "downloadable_as_pdf? is false when the fs form does not support pdf" do
    message_object = fs_message_object(pdf_supported: false, feature_enabled: true)

    assert_not message_object.downloadable_as_pdf?
  end

  test "downloadable_as_pdf? is false when the fs_pdf_visualization feature flag is disabled" do
    message_object = fs_message_object(pdf_supported: true, feature_enabled: false)

    assert_not message_object.downloadable_as_pdf?
  end

  test "a tenant without FS PDFs does not look into its signed forms for one" do
    form = signed_fs_form(pdf_supported: true, feature_enabled: false)
    form.message.tenant

    assert_no_queries_match(/nested_message_objects|fs_forms/) do
      assert_nil form.fs_pdf_source
      assert_not form.fs_pdf_visualization_supported?
    end
  end

  test "the FS PDF source of a form is looked up once for everything a page shows about it" do
    form = signed_fs_form(pdf_supported: true, feature_enabled: true)

    ActiveRecord::Base.uncached do # the query cache would answer the repeated lookups, but not spare the work around them
      source = form.fs_pdf_source
      assert form.fs_pdf_visualization_supported?

      assert_no_queries do
        assert_equal source, form.fs_pdf_source
        assert form.fs_pdf_visualization_supported?
      end
    end
  end

  test "a reloaded form looks its FS PDF source up again" do
    form = signed_fs_form(pdf_supported: true, feature_enabled: false)
    assert_nil form.fs_pdf_source

    form.tenant.enable_feature(:fs_pdf_visualization, force: true)
    form.reload

    assert form.fs_pdf_source
    assert form.fs_pdf_visualization_supported?
  end

  test "mark_signed_by_user removes SignatureRequestedFrom SignerGroup, SignatureRequested Tags and adds SignedBy, Signed Tags after message object is signed by a signer user" do
    message_object = message_objects(:ssd_main_draft_to_be_signed4_draft_form)
    user = users(:ssd_signer)

    message_object.mark_signed_by_user(user)

    assert_not message_object.tags.include?(user.tenant.signer_group.signature_requested_from_tag)
    assert_not message_object.message.thread.tags.include?(user.tenant.signature_requested_tag)
    assert_not message_object.message.thread.tags.include?(user.tenant.signer_group.signature_requested_from_tag)

    assert message_object.tags.include?(user.signed_by_tag)
    assert message_object.message.thread.tags.include?(user.signed_by_tag)
    assert message_object.message.thread.tags.include?(user.tenant.signed_tag)
  end

  test "mark_signed_by_user removes SignatureRequestedFrom SignerGroup, SignatureRequested Tags, adds SignedBy, Signed Tags and keeps SignatureRequestedFrom specific users Tags" do
    message_objects_to_be_signed = [
      message_objects(:ssd_main_draft_to_be_signed3_draft_two_attachment),
      message_objects(:ssd_main_draft_to_be_signed3_draft_two_attachment2),
      message_objects(:ssd_main_draft_to_be_signed4_draft_form),
    ]
    user = users(:ssd_signer)
    another_user = users(:ssd_signer2)

    message_objects_to_be_signed.each do |message_object|
      message_object.mark_signed_by_user(user)

      assert message_object.tags.include?(user.signed_by_tag)
      assert message_object.message.thread.tags.include?(user.signed_by_tag)
    end

    thread_with_signatures_requested_from_other_users = message_objects_to_be_signed.first.message.thread
    thread_with_signatures_requested_from_signer_group_only = message_objects_to_be_signed.last.message.thread

    assert_not thread_with_signatures_requested_from_signer_group_only.tags.include?(user.tenant.signer_group.signature_requested_from_tag)
    assert_not thread_with_signatures_requested_from_signer_group_only.tags.include?(user.tenant.signature_requested_tag)

    assert_not thread_with_signatures_requested_from_other_users.tags.include?(user.tenant.signer_group.signature_requested_from_tag)
    assert thread_with_signatures_requested_from_other_users.tags.include?(another_user.tenant.signature_requested_tag)
    assert thread_with_signatures_requested_from_other_users.tags.include?(another_user.signature_requested_from_tag)
  end

  test "mark_signed_by_user removes SignatureRequestedFrom user, SignatureRequested Tags, adds SignedBy, Signed Tags and keeps SignatureRequestedFrom SignerGroup Tags on other objects" do
    message_object = message_objects(:ssd_main_draft_to_be_signed3_draft_two_form)
    user = users(:ssd_signer2)

    message_object.mark_signed_by_user(user)

    assert message_object.tags.include?(user.signed_by_tag)
    assert message_object.message.thread.tags.include?(user.signed_by_tag)
    assert message_object.message.thread.tags.include?(user.tenant.signature_requested_tag)
    assert message_object.message.thread.tags.include?(user.tenant.signer_group.signature_requested_from_tag)
  end

  test "xml_unsigned_content reads a form in XMLDataContainer with a text longer than 10 MB" do
    message_object = message_objects(:ssd_main_general_draft_two_form)
    message_object.update!(mimetype: "application/vnd.gov.sk.xmldatacontainer+xml")
    message_object.message_object_datum.update!(
      blob: %(<XMLDataContainer xmlns="http://data.gov.sk/def/container/xmldatacontainer+xml/1.1"><XMLData><GeneralAgenda xmlns="http://schemas.gov.sk/form/App.GeneralAgenda/1.9"><subject>predmet</subject><text>#{"a" * 11.megabytes}</text></GeneralAgenda></XMLData></XMLDataContainer>)
    )

    document = message_object.xml_unsigned_content

    assert_empty document.errors
    assert_equal 11.megabytes, document.at_xpath("//*:text").text.size
  end

  test "text_content keeps the XML after a text longer than 10 MB" do
    message_object = message_objects(:ssd_main_general_draft_two_form)
    message_object.message_object_datum.update!(
      blob: %(<GeneralAgenda xmlns="http://schemas.gov.sk/form/App.GeneralAgenda/1.9"><text>#{"a" * 11.megabytes}</text><subject>predmet</subject></GeneralAgenda>)
    )

    assert message_object.text_content.include?("<subject>predmet</subject>")
  end

  private

  def fs_message_object(pdf_supported:, feature_enabled:)
    message_object = message_objects(:fs_accountants_dphv21_form)
    message_object.message.form.update!(pdf_supported: pdf_supported)
    message_object.tenant.enable_feature(:fs_pdf_visualization, force: true) if feature_enabled

    message_object
  end

  # As a thread page loads it.
  def signed_fs_form(pdf_supported:, feature_enabled:)
    message_object = fs_message_object(pdf_supported: pdf_supported, feature_enabled: feature_enabled)
    xml_content = message_object.content
    message_object.update!(is_signed: true, mimetype: "application/vnd.etsi.asic-e+zip")
    message_object.nested_message_objects.create!(name: "form.xml", mimetype: "application/xml", content: xml_content)

    MessageObject.find(message_object.id)
  end
end
