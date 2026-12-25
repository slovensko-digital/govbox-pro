# frozen_string_literal: true

require "test_helper"
require "active_record/testing/query_assertions"

class Fs::MessageDraftTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include ActiveRecord::Assertions::QueryAssertions
  include ActionDispatch::TestProcess::FixtureFile

  test "create_and_validate_with_fs_form method schedules Fs::ValidateMessageDraftJob" do
    author = users(:accountants_basic)

    fs_api = Minitest::Mock.new
    fs_api.expect :parse_form, {
      "subject" => "1122334455",
      "form_identifier" => "3055_781"
    },
                  [file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml").read]

    FsEnvironment.fs_client.stub :api, fs_api do
      assert_enqueued_with(job: Fs::ValidateMessageDraftJob) do
        Fs::MessageDraft.create_and_validate_with_fs_form(form_files: [fixture_file_upload("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml", "application/xml")], author: author)
      end
    end
  end

  test "create_and_validate_with_fs_form method strips DIC (matches box even if extra spaces within DIC in XML file)" do
    author = users(:accountants_basic)

    fs_api = Minitest::Mock.new
    fs_api.expect :parse_form, {
      "subject" => "1122334455          ",
      "form_identifier" => "795_777"
    },
                  [file_fixture("fs/Accountants_main_FS_prehlad_0924.xml").read]

    FsEnvironment.fs_client.stub :api, fs_api do
      Fs::MessageDraft.create_and_validate_with_fs_form(form_files: [fixture_file_upload("fs/Accountants_main_FS_prehlad_0924.xml", "application/xml")], author: author)
    end

    message_draft = Fs::MessageDraft.last
    assert message_draft.thread.box.eql?(boxes(:fs_accountants))
  end

  test "create_and_validate_with_fs_form method adds period tag to thread" do
    author = users(:accountants_basic)

    fs_api = Minitest::Mock.new
    fs_api.expect :parse_form, {
      "subject" => "1122334455",
      "form_identifier" => "795_777",
      "period" => {
        "pretty" => "092024"
      }
    },
                  [file_fixture("fs/Accountants_main_FS_prehlad_0924.xml").read]

    FsEnvironment.fs_client.stub :api, fs_api do
      Fs::MessageDraft.create_and_validate_with_fs_form(form_files: [fixture_file_upload("fs/Accountants_main_FS_prehlad_0924.xml", "application/xml")], author: author)
    end

    message_draft = Fs::MessageDraft.last
    assert_equal message_draft.thread.tags.find_by(name: "092024").present?, true
  end

  test "create_and_validate_with_fs_form method does not add period tag to thread if it is off for the tenant" do
    author = users(:accountants_basic)
    tenant = tenants(:accountants)
    tenant.settings["assign_period_tag_to_thread"] = false
    tenant.save

    fs_api = Minitest::Mock.new
    fs_api.expect :parse_form, {
      "subject" => "1122334455",
      "form_identifier" => "795_777",
      "period" => {
        "pretty" => "092024"
      }
    },
                  [file_fixture("fs/Accountants_main_FS_prehlad_0924.xml").read]

    FsEnvironment.fs_client.stub :api, fs_api do
      Fs::MessageDraft.create_and_validate_with_fs_form(form_files: [fixture_file_upload("fs/Accountants_main_FS_prehlad_0924.xml", "application/xml")], author: author)
    end

    message_draft = Fs::MessageDraft.last
    assert_equal message_draft.thread.tags.find_by(name: "092024").present?, false
  end

  test "create_and_validate_with_fs_form method removes empty xmlns attributes from XML if fs_hotfixes feature is enabled" do
    author = users(:accountants_basic)
    author.tenant.enable_feature(:fs_hotfixes, force: true)

    original_content = file_fixture("fs/Accountants_main_FS_prehlad_0924.xml").read
    content_with_empty_xmlns = original_content.sub("<dokument", '<dokument xmlns=""').gsub("<hlavicka>", '<hlavicka xmlns="">')
    form_file = Rack::Test::UploadedFile.new(StringIO.new(content_with_empty_xmlns), "application/xml", original_filename: "podanie.xml")

    fs_api = Minitest::Mock.new
    fs_api.expect :parse_form, { "subject" => "1122334455", "form_identifier" => "795_777" }, [original_content]

    FsEnvironment.fs_client.stub :api, fs_api do
      Fs::MessageDraft.create_and_validate_with_fs_form(form_files: [form_file], author: author)
    end

    assert_mock fs_api
    assert_equal original_content.b, Fs::MessageDraft.last.form_object.message_object_datum.blob
  end

  test "create_and_validate_with_fs_form method keeps empty xmlns attributes in XML if fs_hotfixes feature is disabled" do
    author = users(:accountants_basic)

    content_with_empty_xmlns = file_fixture("fs/Accountants_main_FS_prehlad_0924.xml").read.sub("<dokument", '<dokument xmlns=""')
    form_file = Rack::Test::UploadedFile.new(StringIO.new(content_with_empty_xmlns), "application/xml", original_filename: "podanie.xml")

    fs_api = Minitest::Mock.new
    fs_api.expect :parse_form, { "subject" => "1122334455", "form_identifier" => "795_777" }, [content_with_empty_xmlns]

    FsEnvironment.fs_client.stub :api, fs_api do
      Fs::MessageDraft.create_and_validate_with_fs_form(form_files: [form_file], author: author)
    end

    assert_mock fs_api
    assert_equal content_with_empty_xmlns.b, Fs::MessageDraft.last.form_object.message_object_datum.blob
  end

  test "create_and_validate_with_fs_form method does not raise if XML does not match any FS form" do
    author = users(:accountants_basic)

    fs_api_handler = Minitest::Mock.new
    fs_api_handler.expect :public_send, OpenStruct.new(status: 404, headers: nil, body: "null"), [:post, 'https://fsapi.test/api/v1/forms/parse', { content: Base64.strict_encode64(file_fixture("fs/random_xml.xml").read) }]

    fs_api_handler_options = Minitest::Mock.new
    fs_api_handler.expect :options, fs_api_handler_options, []
    fs_api_handler_options.expect :timeout=, nil, [900_000]

    assert_nothing_raised do
      FsEnvironment.fs_client.stub :api, Fs::Api.new(ENV.fetch('FS_API_URL'), handler: fs_api_handler) do
        Fs::MessageDraft.create_and_validate_with_fs_form(form_files: [fixture_file_upload("fs/random_xml.xml", "application/xml")], author: author)
      end
    end
  end

  test "create_and_validate_with_fs_form method fires EventBus" do
    author = users(:accountants_basic)

    fs_api = Minitest::Mock.new
    fs_api.expect :parse_form, {
      "subject" => "1122334455",
      "form_identifier" => "3055_781"
    },
                  [file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml").read]

    skip("TODO EventBus fix")

    subscriber1 = Minitest::Mock.new
    subscriber1.expect :perform_later, true, [:message_thread_created, MessageThread]

    subscriber2 = Minitest::Mock.new
    subscriber2.expect :perform_later, true, [:message_created, Fs::MessageDraft]

    EventBus.subscribe_job(:message_thread_created, subscriber1)
    EventBus.subscribe_job(:message_created, subscriber2)

    FsEnvironment.fs_client.stub :api, fs_api do
      Fs::MessageDraft.create_and_validate_with_fs_form(form_files: [fixture_file_upload("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml", "application/xml")], author: author)
    end

    assert_mock subscriber1
    assert_mock subscriber2

    # remove callback
    EventBus.class_variable_get(:@@subscribers_map)[:message_thread_created].pop
    EventBus.class_variable_get(:@@subscribers_map)[:message_created].pop
  end

  test "apply_corrected_xml replaces form content, clears validation errors and re-enqueues validation" do
    message_draft = messages(:fs_accountants_draft_uzmujv14_with_attachment)
    corrected_xml = "<CorrectedForm>fixed</CorrectedForm>"
    message_draft.update!(metadata: message_draft.metadata.merge(
      "status" => "invalid",
      "validation_errors" => { "diff_errors" => ["FS zmenil IČO"], "corrected_xml" => corrected_xml }
    ))

    assert_enqueued_with(job: Fs::ValidateMessageDraftJob) do
      assert message_draft.apply_corrected_xml
    end

    message_draft.reload
    assert_equal corrected_xml, message_draft.form_object.content
    assert_equal({}, message_draft.metadata["validation_errors"])
    assert_equal "being_validated", message_draft.metadata["status"]
  end

  test "apply_corrected_xml returns false and changes nothing when corrected_xml is missing" do
    message_draft = messages(:fs_accountants_draft_uzmujv14_with_attachment)
    original_content = message_draft.form_object.content
    message_draft.update!(metadata: message_draft.metadata.merge(
      "status" => "invalid",
      "validation_errors" => { "diff_errors" => ["FS zmenil IČO"], "corrected_xml" => nil }
    ))

    assert_no_enqueued_jobs only: Fs::ValidateMessageDraftJob do
      assert_not message_draft.apply_corrected_xml
    end

    message_draft.reload
    assert_equal original_content, message_draft.form_object.content
    assert_equal "invalid", message_draft.metadata["status"]
  end

  test "apply_corrected_xml refuses to overwrite a signed form and changes nothing" do
    message_draft = messages(:fs_accountants_draft_uzmujv14_with_attachment)
    message_draft.form_object.update!(is_signed: true)
    original_content = message_draft.form_object.content
    message_draft.update!(metadata: message_draft.metadata.merge(
      "status" => "invalid",
      "validation_errors" => { "diff_errors" => ["FS zmenil IČO"], "corrected_xml" => "<CorrectedForm>fixed</CorrectedForm>" }
    ))

    assert_not message_draft.correctable_xml?

    assert_no_enqueued_jobs only: Fs::ValidateMessageDraftJob do
      assert_not message_draft.apply_corrected_xml
    end

    message_draft.reload
    assert_equal original_content, message_draft.form_object.content
    assert_equal "invalid", message_draft.metadata["status"]
  end

  test "correctable_xml? is true only when a corrected_xml exists and the form is unsigned" do
    message_draft = messages(:fs_accountants_draft_uzmujv14_with_attachment)

    message_draft.metadata["validation_errors"] = { "corrected_xml" => "<xml/>" }
    assert message_draft.correctable_xml?

    message_draft.metadata["validation_errors"] = { "corrected_xml" => nil }
    assert_not message_draft.correctable_xml?
  end

  test "correctable_xml? is false while a new validation is already running" do
    message_draft = messages(:fs_accountants_draft_uzmujv14_with_attachment)
    message_draft.metadata["validation_errors"] = { "corrected_xml" => "<xml/>" }

    message_draft.metadata["status"] = "being_validated"
    assert_not message_draft.correctable_xml?

    message_draft.metadata["status"] = "being_submitted"
    assert_not message_draft.correctable_xml?

    message_draft.metadata["status"] = "invalid"
    assert message_draft.correctable_xml?
  end

  test "diff_error_descriptions maps identifier field change to friendly label" do
    message_draft = messages(:fs_accountants_draft_uzmujv14)
    message_draft.metadata["validation_errors"] = { "diff_errors" => ["3c3\n<       <ico>12345678</ico>\n---\n>       <ico>87654321</ico>"] }

    assert_equal ["IČO: pôvodne 12345678 → opravené 87654321"], message_draft.diff_error_descriptions
  end

  test "diff_error_descriptions handles namespaced elements" do
    message_draft = messages(:fs_accountants_draft_uzmujv14)
    message_draft.metadata["validation_errors"] = { "diff_errors" => ["1c1\n< <ns0:dic>1020304050</ns0:dic>\n---\n> <ns0:dic>9999999999</ns0:dic>"] }

    assert_equal ["DIČ: pôvodne 1020304050 → opravené 9999999999"], message_draft.diff_error_descriptions
  end

  test "diff_error_descriptions falls back to raw element name for unknown fields" do
    message_draft = messages(:fs_accountants_draft_uzmujv14)
    message_draft.metadata["validation_errors"] = { "diff_errors" => ["1c1\n< <nejakePole>a</nejakePole>\n---\n> <nejakePole>b</nejakePole>"] }

    assert_equal ["nejakePole: pôvodne a → opravené b"], message_draft.diff_error_descriptions
  end

  test "diff_error_descriptions reports multiple changes" do
    message_draft = messages(:fs_accountants_draft_uzmujv14)
    message_draft.metadata["validation_errors"] = { "diff_errors" => [
      "3c3\n<   <ico>11111111</ico>\n---\n>   <ico>22222222</ico>\n7c7\n<   <psc>81101</psc>\n---\n>   <psc>81102</psc>"
    ] }

    assert_equal ["IČO: pôvodne 11111111 → opravené 22222222", "PSČ: pôvodne 81101 → opravené 81102"], message_draft.diff_error_descriptions
  end

  test "diff_error_descriptions keeps changes paired when an added-only hunk sits between them" do
    message_draft = messages(:fs_accountants_draft_uzmujv14)
    message_draft.metadata["validation_errors"] = { "diff_errors" => [
      "29c29\n<   <datumZaplatenia>15.3.2025</datumZaplatenia>\n---\n>   <datumZaplatenia>15.03.2025</datumZaplatenia>\n" \
      "34a35\n>     <riadok/>\n" \
      "58c59\n<   <podpis>0</podpis>\n---\n>   <podpis>1</podpis>"
    ] }

    assert_equal ["datumZaplatenia: pôvodne 15.3.2025 → opravené 15.03.2025", "podpis: pôvodne 0 → opravené 1"], message_draft.diff_error_descriptions
  end

  test "diff_error_descriptions reports a value the form cleared" do
    message_draft = messages(:fs_accountants_draft_uzmujv14)
    message_draft.metadata["validation_errors"] = { "diff_errors" => [
      "39c39\n<       <mesiac>04</mesiac>\n---\n>       <mesiac>4</mesiac>\n" \
      "46c46\n<         <kodStatu>cz</kodStatu>\n---\n>         <kodStatu/>"
    ] }

    assert_equal ["mesiac: pôvodne 04 → opravené 4", "kodStatu: pôvodne cz → opravené (prázdne)"], message_draft.diff_error_descriptions
  end

  test "diff_error_descriptions reports a value the form filled in" do
    message_draft = messages(:fs_accountants_draft_uzmujv14)
    message_draft.metadata["validation_errors"] = { "diff_errors" => ["12c12\n<     <zaRok/>\n---\n>     <zaRok>2025</zaRok>"] }

    assert_equal ["zaRok: pôvodne (prázdne) → opravené 2025"], message_draft.diff_error_descriptions
  end

  test "diff_error_descriptions returns generic description when diff is unparseable" do
    message_draft = messages(:fs_accountants_draft_uzmujv14)
    message_draft.metadata["validation_errors"] = { "diff_errors" => [
      "garbage without diff markers",
      "5a6,7\n>       <novaSekcia>\n>       </novaSekcia>",
      "1c1\n< <?xml version=\"1.0\" encoding=\"UTF-8\"?>\n---\n> <?xml version=\"1.0\" encoding=\"utf-8\"?>"
    ] }

    assert_equal ["Niektoré údaje sa zmenili, pred odoslaním ich skontrolujte vo formulári."] * 3, message_draft.diff_error_descriptions
  end

  test "validate_and_process marks message as invalid if there are validation errors" do
    message_draft = messages(:fs_accountants_draft_uzmujv14)
    message_draft.validate_and_process

    assert_equal 'invalid', message_draft.metadata['status']
    assert message_draft.thread.tags.include?(message_draft.tenant.validation_error_tag)
    assert message_draft.thread.tags.include?(message_draft.tenant.problem_tag)
    assert_includes message_draft.metadata['validation_errors']['internal_errors'], "Chýba požadovaná príloha pre UVPOD3_UA (minimum je 1)."
  end

  test "validate_and_process unassigns signature requested tags if there are validation errors" do
    message_draft = messages(:fs_accountants_draft_uzmujv14)
    signature_requested_tag = tags(:accountants_signers_signature_requested)
    message_draft.thread.assign_tag(signature_requested_tag)
    message_draft.form_object.assign_tag(signature_requested_tag)
    message_draft.validate_and_process

    assert_not message_draft.thread.tags.include?(signature_requested_tag)
    assert_not message_draft.form_object.tags.include?(signature_requested_tag)
  end

  test "validate_and_process sets status to created if no errors or warnings" do
    message_draft = messages(:fs_accountants_outbox)
    message_draft.validate_and_process

    assert_equal 'created', message_draft.metadata['status']
    assert_not message_draft.metadata['validation_errors']['internal_errors'].any?
  end

  test "validate_and_process removes problem and validation error tags if no errors or warnings" do
    message_draft = messages(:fs_accountants_outbox)
    message_draft.thread.assign_tag(message_draft.tenant.problem_tag)
    message_draft.validate_and_process

    assert_not message_draft.thread.tags.include?(message_draft.tenant.validation_error_tag)
    assert_not message_draft.thread.tags.include?(message_draft.tenant.problem_tag)
  end

  test "validate_and_process adds problem and validation warning tags if warnings exist" do
    message_draft = messages(:fs_accountants_outbox)
    message_draft.metadata['validation_errors']['warnings'] << "A warning"
    message_draft.validate_and_process

    assert_equal 'created', message_draft.metadata['status']
    assert message_draft.thread.tags.include?(message_draft.tenant.validation_warning_tag)
    assert message_draft.thread.tags.include?(message_draft.tenant.problem_tag)
  end

  test "validate_and_process requests signature if required and not signed" do
    message_draft = messages(:fs_accountants_outbox)
    message_draft.validate_and_process

    assert_equal 'created', message_draft.metadata['status']
    assert message_draft.form_object.tags.any? { |tag| tag.type == 'SignatureRequestedFromTag' }
    assert message_draft.thread.tags.any? { |tag| tag.type == 'SignatureRequestedFromTag' }
  end

  test "validate_and_process requests signature from the owner of the single api connection of the box" do
    message_draft = messages(:fs_accountants_outbox)
    owner = users(:accountants_user2)
    owner.groups << owner.tenant.signer_group
    api_connections(:fs_api_connection1).update(owner: owner)

    message_draft.validate_and_process

    assert_includes message_draft.form_object.tags.reload, owner.signature_requested_from_tag
    assert_includes message_draft.thread.tags.reload, owner.signature_requested_from_tag
    assert_not_includes message_draft.form_object.tags, tags(:accountants_signers_signature_requested)
  end

  test "validate_and_process requests signature from the only user who can sign if the box has connections with and without owner" do
    message_draft = messages(:fs_accountants_outbox)
    owner = users(:accountants_user2)
    owner.groups << owner.tenant.signer_group
    users(:accountants_basic).groups << owner.tenant.signer_group
    message_draft.box.api_connections << api_connections(:fs_api_connection2).tap { |c| c.update!(owner: owner) }

    message_draft.validate_and_process

    assert_includes message_draft.form_object.tags.reload, owner.signature_requested_from_tag
    assert_not_includes message_draft.form_object.tags, tags(:accountants_signers_signature_requested)
  end

  test "validate_and_process requests signature from signer group if the box has a single api connection without owner even with a single signer in tenant" do
    message_draft = messages(:fs_accountants_outbox)
    users(:accountants_basic).groups << tenants(:accountants).signer_group

    message_draft.validate_and_process

    assert_includes message_draft.form_object.tags.reload, tags(:accountants_signers_signature_requested)
    assert_not_includes message_draft.form_object.tags, users(:accountants_basic).signature_requested_from_tag
  end

  test "automatic group signature request on a shared connection skips personal signer group queries" do
    message_draft = messages(:fs_accountants_outbox)
    users(:accountants_basic).groups << tenants(:accountants).signer_group

    assert_no_queries_match(/FROM "groups" INNER JOIN "group_memberships"/) do
      message_draft.signature_target_group
    end
  end

  test "automatic signature request loads personal signer groups in one batch for multiple owners" do
    draft = messages(:fs_accountants_outbox)
    signer_group = tenants(:accountants).signer_group
    first_owner = users(:accountants_basic)
    second_owner = users(:accountants_user2)
    signer_group.users << [first_owner, second_owner]
    api_connections(:fs_api_connection1).update!(owner: first_owner)
    draft.box.api_connections << api_connections(:fs_api_connection2).tap { |connection| connection.update!(owner: second_owner) }

    assert_no_queries_match(/FROM "groups" INNER JOIN "group_memberships".*WHERE "group_memberships"\."user_id" = /) do
      draft.signature_target_group
    end
  end

  test "validate_and_process requests signature from signer group if multiple owners of api connections of the box can sign" do
    message_draft = messages(:fs_accountants_outbox)
    users(:accountants_basic).groups << tenants(:accountants).signer_group
    users(:accountants_user2).groups << tenants(:accountants).signer_group
    api_connections(:fs_api_connection1).update!(owner: users(:accountants_basic))
    message_draft.box.api_connections << api_connections(:fs_api_connection2).tap { |c| c.update!(owner: users(:accountants_user2)) }

    message_draft.validate_and_process

    assert_includes message_draft.form_object.tags.reload, tags(:accountants_signers_signature_requested)
  end

  test "validate_and_process requests signature from signer group if the owner of the single api connection of the box is not a signer" do
    message_draft = messages(:fs_accountants_outbox)
    api_connections(:fs_api_connection1).update(owner: users(:accountants_user2))

    message_draft.validate_and_process

    assert_includes message_draft.form_object.tags.reload, tags(:accountants_signers_signature_requested)
  end

  test "author mode addresses the author only if they can sign" do
    draft = messages(:fs_accountants_outbox)
    draft.tenant.update!(signature_request_mode: "author")
    signer_group = draft.tenant.signer_group
    signer_group.users << draft.author

    assert_equal draft.author.signature_requested_from_tag, draft.signature_target_group.signature_requested_from_tag

    draft.author = users(:accountants_user2)
    assert_equal signer_group.signature_requested_from_tag, draft.signature_target_group.signature_requested_from_tag
  end

  test "signable_by? returns false for a signer who does not own the single api connection of the box" do
    user = users(:accountants_basic)
    user.groups << user.tenant.signer_group

    box = boxes(:fs_accountants)
    box.api_connections.destroy_all
    box.api_connections << api_connections(:fs_api_connection1).tap { |c| c.update(owner: users(:accountants_user2)) }

    message_draft = Fs::MessageDraft.new(author: user, thread: MessageThread.new(box: box))

    assert_not message_draft.signable_by?(user)
  end

  test "signable_by? returns true for a signer who owns the single api connection of the box" do
    owner = users(:accountants_user2)
    owner.groups << owner.tenant.signer_group

    box = boxes(:fs_accountants)
    box.api_connections.destroy_all
    box.api_connections << api_connections(:fs_api_connection1).tap { |c| c.update(owner: owner) }

    message_draft = Fs::MessageDraft.new(author: users(:accountants_basic), thread: MessageThread.new(box: box))

    assert message_draft.signable_by?(owner)
  end

  test "signable_by? returns false for a non-signer who owns the single api connection of the box" do
    owner = users(:accountants_user2)

    box = boxes(:fs_accountants)
    box.api_connections.destroy_all
    box.api_connections << api_connections(:fs_api_connection1).tap { |c| c.update(owner: owner) }

    message_draft = Fs::MessageDraft.new(author: owner, thread: MessageThread.new(box: box))

    assert_not message_draft.signable_by?(owner)
  end

  test "signable_by? returns true for any signer if the box has a single api connection without owner" do
    user = users(:accountants_basic)
    user.groups << user.tenant.signer_group

    box = boxes(:fs_accountants)
    box.api_connections.destroy_all
    box.api_connections << api_connections(:fs_api_connection1).tap { |c| c.update(owner: nil) }

    message_draft = Fs::MessageDraft.new(author: users(:accountants_user2), thread: MessageThread.new(box: box))

    assert message_draft.signable_by?(user)
  end

  test "a draft awaiting signature can be signed while its only shared connection is active" do
    draft = messages(:fs_accountants_draft_uzmujv14_with_attachment)
    signer = users(:accountants_basic)
    signer.groups << draft.tenant.signer_group
    draft.form_object.add_signature_requested_from_group(signer.user_group)
    box_connection = draft.box.boxes_api_connections.sole
    assert_nil box_connection.api_connection.owner

    assert_not draft.submittable?
    assert draft.signable_by?(signer)

    box_connection.update!(active: false)
    assert_not draft.signable_by?(signer)

    box_connection.update!(active: true)
    assert draft.signable_by?(signer)
  end

  test "an inactive personal connection does not prevent using the only active shared connection" do
    draft = messages(:fs_accountants_outbox)
    signer = users(:accountants_basic)
    signer.groups << draft.tenant.signer_group
    draft.box.boxes_api_connections.create!(api_connection: api_connections(:fs_api_connection5), active: false)

    assert draft.signable_by?(signer)
    assert_equal api_connections(:fs_api_connection1), draft.find_api_connection_for_submission
  end

  test "signable_by? returns false for a signer without own api connection if the box has multiple connections including one without owner" do
    user = users(:accountants_basic)
    user.groups << user.tenant.signer_group

    box = boxes(:fs_accountants)
    box.api_connections.destroy_all
    box.api_connections << api_connections(:fs_api_connection1).tap { |c| c.update(owner: nil) }
    box.api_connections << api_connections(:fs_api_connection2).tap { |c| c.update(owner: users(:accountants_user2)) }

    message_draft = Fs::MessageDraft.new(author: user, thread: MessageThread.new(box: box))

    assert_not message_draft.signable_by?(user)
  end

  test "signable_by? returns false for a signer whose own api connection for the box is inactive" do
    user = users(:accountants_basic)
    user.groups << user.tenant.signer_group

    box = boxes(:fs_accountants)
    box.api_connections.destroy_all
    box.api_connections << api_connections(:fs_api_connection1).tap { |c| c.update(owner: user) }
    box.api_connections << api_connections(:fs_api_connection2).tap { |c| c.update(owner: users(:accountants_user2)) }
    box.boxes_api_connections.find_by(api_connection: api_connections(:fs_api_connection1)).update!(active: false)

    message_draft = Fs::MessageDraft.new(author: user, thread: MessageThread.new(box: box))

    assert_not message_draft.signable_by?(user)
  end

  test "signer_groups contains only user groups of signers who own an active api connection of the box" do
    users(:accountants_basic).groups << tenants(:accountants).signer_group
    users(:accountants_user2).groups << tenants(:accountants).signer_group
    api_connections(:fs_api_connection1).update!(owner: users(:accountants_user2))

    message_draft = messages(:fs_accountants_draft_uzmujv14_with_attachment)
    message_draft.box.boxes_api_connections.create!(api_connection: api_connections(:fs_api_connection4), active: false)

    assert_equal [groups(:accountants_user2_group)], message_draft.signer_groups
  end

  test "signer_groups contains all signers and the signer group if the box has a single api connection without owner" do
    users(:accountants_basic).groups << tenants(:accountants).signer_group
    users(:accountants_user2).groups << tenants(:accountants).signer_group

    message_draft = messages(:fs_accountants_draft_uzmujv14_with_attachment)

    assert_equal [groups(:accountants_basic_user), groups(:accountants_signers), groups(:accountants_user2_group)].sort_by(&:id), message_draft.signer_groups.sort_by(&:id)
  end

  test "submittable? returns false for inactive box" do
    message_draft = messages(:fs_accountants_draft)
    message_draft.metadata["status"] = "created"
    message_draft.box.update!(active: false)

    message_draft.define_singleton_method(:form_object) { Struct.new(:content).new("payload") }

    message_draft.stub :any_objects_with_requested_signature?, false do
      message_draft.stub :valid?, true do
        assert_not message_draft.submittable?
      end
    end
  end

  test "build_html_visualization uses HTML XSLT only if fs_html_visualization feature is enabled" do
    message_draft = messages(:fs_accountants_draft_vp_danv24)
    message_draft.form.related_documents.create!(document_type: "CLS_F_XSLT_HTML", language: "sk", data: <<~XSLT)
      <xsl:stylesheet version="1.0" xmlns:xsl="http://www.w3.org/1999/XSL/Transform">
        <xsl:template match="/"><html><body><img src="./logo.png"/><img src="https://example.com/logo.png"/><div id="html-visualization"><xsl:value-of select="//valObec"/></div></body></html></xsl:template>
      </xsl:stylesheet>
    XSLT

    assert_no_match "html-visualization", message_draft.build_html_visualization

    message_draft.tenant.enable_feature(:fs_html_visualization, force: true)

    html_visualization = message_draft.build_html_visualization

    assert_match '<div id="html-visualization">Obec</div>', html_visualization
    assert_match %(<img src="#{ENV['FS_FORMS_STORAGE_API_URL']}/#{message_draft.form.slug}/1.0/Content/logo.png">), html_visualization
    assert_match '<img src="https://example.com/logo.png">', html_visualization
  end

  test "build_html_visualization hides FS form parts that only work with JavaScript" do
    message_draft = messages(:fs_accountants_draft_vp_danv24)
    message_draft.tenant.enable_feature(:fs_html_visualization, force: true)
    message_draft.form.related_documents.create!(document_type: "CLS_F_XSLT_HTML", language: "sk", data: <<~XSLT)
      <xsl:stylesheet version="1.0" xmlns:xsl="http://www.w3.org/1999/XSL/Transform">
        <xsl:template match="/"><html><body><noscript><p>Pre kompletnú funkčnosť aplikácie je potrebné povoliť JavaScript</p></noscript></body></html></xsl:template>
      </xsl:stylesheet>
    XSLT

    assert_match "noscript, #buttonsPlaceholder, #statusDialog { display: none; }", message_draft.build_html_visualization
  end

  test "build_html_visualization uses TXT XSLT for large forms even if fs_html_visualization feature is enabled" do
    message_draft = messages(:fs_accountants_draft_vp_danv24)
    message_draft.tenant.enable_feature(:fs_html_visualization, force: true)
    message_draft.form.related_documents.create!(document_type: "CLS_F_XSLT_HTML", language: "sk", data: <<~XSLT)
      <xsl:stylesheet version="1.0" xmlns:xsl="http://www.w3.org/1999/XSL/Transform">
        <xsl:template match="/"><html><body><div id="html-visualization"/></body></html></xsl:template>
      </xsl:stylesheet>
    XSLT
    message_draft.form_object.message_object_datum.update_column(:blob, message_draft.form_object.content.sub("Text podania", "x" * 251.kilobytes))

    assert_no_match "html-visualization", message_draft.reload.build_html_visualization
  end

  test "build_html_visualization uses TXT XSLT if the HTML is too large to be printed to PDF" do
    message_draft = messages(:fs_accountants_draft_vp_danv24)
    message_draft.tenant.enable_feature(:fs_html_visualization, force: true)
    create_html_xslt(message_draft.form, '<div id="html-visualization"/>')

    assert_match "html-visualization", message_draft.build_html_visualization

    stub_const(Fs::MessageHelper, :MAX_HTML_SIZE, 10) do
      html_visualization = message_draft.build_html_visualization

      assert_no_match "html-visualization", html_visualization
      assert_match "Text podania", html_visualization
    end
  end

  test "build_html_visualization keeps too large HTML if the form has no TXT XSLT" do
    message_draft = messages(:fs_accountants_draft_vp_danv24)
    message_draft.tenant.enable_feature(:fs_html_visualization, force: true)
    create_html_xslt(message_draft.form, '<div id="html-visualization"/>')
    message_draft.form.related_documents.where(document_type: "CLS_F_XSLT_TXT_SGN").destroy_all

    stub_const(Fs::MessageHelper, :MAX_HTML_SIZE, 10) do
      assert_match "html-visualization", message_draft.build_html_visualization
    end
  end

  test "build_html_visualization uses TXT XSLT and reports the error if the HTML XSLT fails" do
    message_draft = messages(:fs_accountants_draft_vp_danv24)
    message_draft.tenant.enable_feature(:fs_html_visualization, force: true)
    create_html_xslt(message_draft.form, '<xsl:message terminate="yes">broken form</xsl:message>')

    reported = []
    html_visualization = Rollbar.stub(:error, ->(*args) { reported << args }) { message_draft.build_html_visualization }

    assert_match "Text podania", html_visualization
    assert_equal [{ message_id: message_draft.id, form: message_draft.form.slug }], reported.map(&:last)
  end

  private

  def create_html_xslt(form, body)
    form.related_documents.create!(document_type: "CLS_F_XSLT_HTML", language: "sk", data: <<~XSLT)
      <xsl:stylesheet version="1.0" xmlns:xsl="http://www.w3.org/1999/XSL/Transform">
        <xsl:template match="/"><html><body>#{body}</body></html></xsl:template>
      </xsl:stylesheet>
    XSLT
  end
end
