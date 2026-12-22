require 'test_helper'
require 'helpers/good_job_helper'

class Automation::RuleTest < ActiveSupport::TestCase
  include GoodJobHelper
  include ActionDispatch::TestProcess::FixtureFile
  test 'should update condition with nested attributes and cleanup as in model' do
    automation_rule = automation_rules(:one)

    automation_rule_params = {
      'conditions_attributes' => {
        '0' => {
          'id' => automation_conditions(:one).id.to_s,
          'attr' => 'box',
          'type' => 'Automation::BoxCondition',
          'condition_object_type' => 'Box',
          'condition_object_id' => boxes(:ssd_main).id.to_s
        }
      },
      'id' => automation_rules(:one).id.to_s,
      'name' => 'testujeme',
      'trigger_event' => 'message_created',
      'actions_attributes' => {
        '0' => {
          'type' => 'Automation::AddMessageThreadTagAction',
          'action_object_type' => 'Tag',
          'action_object_id' => tags(:ssd_finance).id.to_s
        }
      }
    }

    automation_rule.update(automation_rule_params)

    # necessary to re-read from DB due to recasting in the test
    automation_condition_one = Automation::Condition.find(automation_conditions(:one).id)

    assert_nil automation_condition_one.value
    assert_equal automation_condition_one.condition_object_id, boxes(:ssd_main).id
    assert_equal automation_condition_one.condition_object_type, 'Box'
  end

  test 'should run an automation on message created ContainsCondition AddMessageThreadTagAction' do
    govbox_message = govbox_messages(:one)

    Govbox::Message.create_message_with_thread!(govbox_message)
    travel_to(15.minutes.from_now) { GoodJob.perform_inline }
    message = Message.last
    message.reload

    assert_includes message.thread.tags, tags(:ssd_construction)
  end

  test 'should run an automation on message created MetadataValueCondition AddMessageThreadTagAction' do
    govbox_message = govbox_messages(:one)

    Govbox::Message.create_message_with_thread!(govbox_message)
    travel_to(15.minutes.from_now) { GoodJob.perform_inline }
    message = Message.last

    assert_includes message.thread.tags, tags(:ssd_office)
    assert_not_includes message.tags, tags(:ssd_office)
  end

  test 'should run an automation on message created BoxCondition AddMessageThreadTagAction' do
    govbox_message = govbox_messages(:one)

    Govbox::Message.create_message_with_thread!(govbox_message)
    travel_to(15.minutes.from_now) { GoodJob.perform_inline }
    message = Message.last

    assert_includes message.thread.tags, tags(:ssd_print)
    assert_not_includes message.tags, tags(:ssd_print)
  end

  test 'should run an automation on message created AttachmentContainsConidition AddMessageThreadTagAction AddMessageExportMetadataBoxNameAction' do
    govbox_message = govbox_messages(:ssd_crac)

    Govbox::Message.create_message_with_thread!(govbox_message)
    travel_to(15.minutes.from_now) { GoodJob.perform_inline }
    message = Message.last

    assert_includes message.thread.tags, tags(:ssd_crac_success)
    assert_not_includes message.tags, tags(:ssd_crac_success)
    assert_equal "BOX NAME", message.export_metadata["box_name"]
  end

  test 'should run an automation on message created outbox BooleanCondition, edesk_class MessageMetadataValueNotCondition UnassignMessageThreadTagAction if conditions satisfied' do
    tag = tags(:ssd_done)
    message_thread = message_threads(:ssd_main_done)
    govbox_message = govbox_messages(:ssd_done_new)

    assert_includes message_thread.tags, tag

    Govbox::Message.create_message_with_thread!(govbox_message)
    travel_to(15.minutes.from_now) { GoodJob.perform_inline }

    assert_not_includes message_thread.tags.reload, tag
  end

  test 'should run an automation on message - adds S potvrdenkou tag if conditions satisfied' do
    tag = tags(:accountants_s_potvrdenkou)
    inbox_message = messages(:fs_accountants_thread1_inbox_message)

    assert_not_includes inbox_message.thread.tags, tag

    Automation::ApplyRulesForEventJob.perform_later("message_created", inbox_message)
    travel_to(15.minutes.from_now) { GoodJob.perform_inline }

    assert_includes inbox_message.thread.tags.reload, tag
  end

  test 'should run an automation on message - adds S neoverenou potvrdenkou tag if conditions satisfied' do
    tag = tags(:accountants_s_neoverenou_potvrdenkou)
    inbox_message = messages(:fs_accountants_thread2_inbox_message)

    assert_not_includes inbox_message.thread.tags, tag

    Automation::ApplyRulesForEventJob.perform_later("message_created", inbox_message)
    travel_to(15.minutes.from_now) { GoodJob.perform_inline }

    assert_includes inbox_message.thread.tags.reload, tag
  end

  test 'should run an automation on message - removes S neoverenou potvrdenkou tag and adds S potvrdenkou tag if conditions satisfied' do
    neoverena_potvrdenka_tag = tags(:accountants_s_neoverenou_potvrdenkou)
    inbox_message = messages(:fs_accountants_thread2_inbox_message)
    inbox_message.thread.assign_tag(neoverena_potvrdenka_tag)

    inbox_message.metadata["fs_submission_verification_status"] = {
      "name" => "Platné",
      "description" => "Overenie platnosti podpisov podania bolo ukončené. Všetky podpisy sú platné."
    }
    inbox_message.save

    Automation::ApplyRulesForEventJob.perform_later("message_updated", inbox_message)
    travel_to(15.minutes.from_now) { GoodJob.perform_inline }

    overena_potvrdenka_tag = tags(:accountants_s_potvrdenkou)

    assert_not_includes inbox_message.thread.tags.reload, neoverena_potvrdenka_tag
    assert_includes inbox_message.thread.tags.reload, overena_potvrdenka_tag
  end

  test 'should not run an automation on message created outbox BooleanCondition, edesk_class MessageMetadataValueNotCondition UnassignMessageThreadTagAction if outbox message delivered' do
    tag = tags(:ssd_done)
    message_thread = message_threads(:ssd_main_done)
    govbox_message = govbox_messages(:ssd_outbox)

    govbox_message.update_column(:correlation_id, 'd2d6ab13-347e-49f4-9c3b-0b8390430870')

    assert_includes message_thread.tags, tag

    Govbox::Message.create_message_with_thread!(govbox_message)
    travel_to(15.minutes.from_now) { GoodJob.perform_inline }

    assert_includes message_thread.tags, tag
  end

  test 'should not run an automation on message created outbox BooleanCondition, edesk_class MessageMetadataValueNotCondition UnassignMessageThreadTagAction if POSTING_CONFIRMATION delivered' do
    tag = tags(:ssd_done)
    message_thread = message_threads(:ssd_main_done)
    govbox_message = govbox_messages(:ssd_main_done_posting_confirmation)

    govbox_message.update_column(:correlation_id, 'd2d6ab13-347e-49f4-9c3b-0b8390430870')

    assert_includes message_thread.tags, tag

    Govbox::Message.create_message_with_thread!(govbox_message)
    travel_to(15.minutes.from_now) { GoodJob.perform_inline }

    assert_includes message_thread.tags, tag
  end

  test 'should run an automation on message created ApiConnectionCondition AddMessageThreadTagAction' do
    author = users(:accountants_basic)

    fs_api = Minitest::Mock.new
    fs_api.expect :parse_form, {
      "subject" => "1122334455",
      "form_identifier" => "3055_781"
    },
    [file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml").read]
    fs_api.expect :post_validation, {
      "status" => 202,
      "body" => nil,
      "headers" => {}
    },
    ["716_626", Base64.strict_encode64(file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml").read)]

    FsEnvironment.fs_client.stub :api, fs_api do
        Fs::MessageDraft.create_and_validate_with_fs_form(form_files: [fixture_file_upload("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml", "application/xml")], author: author)
    end
    travel_to(15.minutes.from_now) { GoodJob.perform_inline }
    message_draft = Fs::MessageDraft.last
    assert_includes message_draft.thread.tags, tags(:api_connection_tag)
  end

  test 'should run an automation on message created AuthorHasApiConnectionCondition ValueCondition AddSignatureRequestedFromAuthorMessageThreadTagAction (if author has API connection for the box)' do
    author = users(:accountants_user2)
    signature_requested_from_author_tag = tags(:accountants_user2_signature_requested)

    fs_api = Minitest::Mock.new
    fs_api.expect :parse_form, {
      "subject" => "9988665533",
      "form_identifier" => "3055_781"
    },
    [file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml").read]
    fs_api.expect :post_validation, {
      "status" => 202,
      "body" => nil,
      "headers" => {}
    },
    ["716_626", Base64.strict_encode64(file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml").read)]

    FsEnvironment.fs_client.stub :api, fs_api do
        Fs::MessageDraft.create_and_validate_with_fs_form(form_files: [fixture_file_upload("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml", "application/xml")], author: author)
    end
    travel_to(15.minutes.from_now) { GoodJob.perform_inline }
    message_draft = Fs::MessageDraft.last
    assert_includes message_draft.thread.tags, signature_requested_from_author_tag
  end

  test 'should not run an automation on message created AuthorHasApiConnectionCondition ValueCondition AddSignatureRequestedFromAuthorMessageThreadTagAction (if author does not have API connection for the box)' do
    author = users(:accountants_user4)
    signature_requested_from_author_tag = tags(:accountants_user4_signature_requested)

    fs_api = Minitest::Mock.new
    fs_api.expect :parse_form, {
      "subject" => "9988665533",
      "form_identifier" => "3055_781"
    },
    [file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml").read]
    fs_api.expect :post_validation, {
      "status" => 202,
      "body" => nil,
      "headers" => {}
    },
    ["716_626", Base64.strict_encode64(file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml").read)]

    FsEnvironment.fs_client.stub :api, fs_api do
        Fs::MessageDraft.create_and_validate_with_fs_form(form_files: [fixture_file_upload("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml", "application/xml")], author: author)
    end
    travel_to(15.minutes.from_now) { GoodJob.perform_inline }
    message_draft = Fs::MessageDraft.last
    assert_not_includes message_draft.thread.tags, signature_requested_from_author_tag
  end

  test 'does not run an automation unless ValueCondition satisfied' do
    author = users(:accountants_basic)

    rule = automation_rules(:add_tag_api_connection)
    rule.conditions.create(type: "Automation::ValueCondition", attr: "type", value: "Message")

    fs_api = Minitest::Mock.new
    fs_api.expect :parse_form, {
      "subject" => "1122334455",
      "form_identifier" => "3055_781"
    },
    [file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml").read]
    fs_api.expect :post_validation, {
      "status" => 202,
      "body" => nil,
      "headers" => {}
    },
    ["716_626", Base64.strict_encode64(file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml").read)]

    FsEnvironment.fs_client.stub :api, fs_api do
        Fs::MessageDraft.create_and_validate_with_fs_form(form_files: [fixture_file_upload("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml", "application/xml")], author: author)
    end
    travel_to(15.minutes.from_now) { GoodJob.perform_inline }
    message_draft = Fs::MessageDraft.last
    assert_not_includes message_draft.thread.tags, tags(:api_connection_tag)
  end

  test 'runs an automation if ValueCondition satisfied' do
    author = users(:accountants_basic)

    rule = automation_rules(:add_tag_api_connection)
    rule.conditions.create(type: "Automation::ValueCondition", attr: "type", value: "Fs::MessageDraft")

    fs_api = Minitest::Mock.new
    fs_api.expect :parse_form, {
      "subject" => "1122334455",
      "form_identifier" => "3055_781"
    },
    [file_fixture("fs/1122334455_fs3055_781__sprava_dani_2023.xml").read]
    fs_api.expect :post_validation, {
      "status" => 202,
      "body" => nil,
      "headers" => {}
    },
    ["716_626", Base64.strict_encode64(file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml").read)]

    FsEnvironment.fs_client.stub :api, fs_api do
        Fs::MessageDraft.create_and_validate_with_fs_form(form_files: [fixture_file_upload("fs/1122334455_fs3055_781__sprava_dani_2023.xml", "application/xml")], author: author)
    end
    travel_to(15.minutes.from_now) { GoodJob.perform_inline }
    message_draft = Fs::MessageDraft.last
    assert_includes message_draft.thread.title, "1122334455"
  end

  test 'should run an automation on message created BooleanCondition AttachmentsPresentCondition ChangeMessageThreadTitleAction' do
    message = messages(:ssd_main_general_one)
    EventBus.publish(:message_thread_with_message_created, message)

    travel_to(15.minutes.from_now) { GoodJob.perform_inline }

    assert_includes message.thread.reload.title, "Inbox message with attachments"
  end

  test 'AddSignatureRequestedFromAuthorMessageThreadTagAction keeps the tag if the author has already been asked to sign' do
    message_draft, tag = draft_with_signature_requested_from_author

    assert_no_difference -> { message_draft.thread.message_threads_tags.count } do
      Automation.run_rules_for(message_draft, "message_created")
    end
    assert_includes message_draft.thread.tags.reload, tag
  end

  test 'AddSignatureRequestedFromAuthorMessageThreadTagAction does not add the tag to a draft that is already signed' do
    message_draft, tag = draft_with_signature_requested_from_author
    message_draft.form_object.update!(is_signed: true)
    message_draft.form_object.mark_signed_by_user(message_draft.author)

    Automation.run_rules_for(message_draft, "message_created")

    assert_not_includes message_draft.thread.tags.reload, tag
  end

  private

  def draft_with_signature_requested_from_author
    message_draft = messages(:fs_accountants_draft)
    message_draft.update!(author: users(:accountants_user2))
    GroupMembership.find_or_create_by!(user: message_draft.author, group: message_draft.tenant.signer_group)
    message_draft.form_object.update!(is_signed: false)

    tag = message_draft.author.signature_requested_from_tag
    tag.assign_to_message_object(message_draft.form_object)
    tag.assign_to_thread(message_draft.thread)

    [message_draft, tag]
  end
end
