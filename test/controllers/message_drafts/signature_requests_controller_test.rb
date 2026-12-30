require "test_helper"
require "active_record/testing/query_assertions"

class MessageDrafts::SignatureRequestsControllerTest < ActionController::TestCase
  include ActiveRecord::Assertions::QueryAssertions

  setup do
    @tenant = tenants(:accountants)
    @user = users(:accountants_basic)
    @owner = users(:accountants_user2)
    @user.groups << @tenant.signer_group
    @owner.groups << @tenant.signer_group
    api_connections(:fs_api_connection1).update!(owner: @owner)

    @message_draft = messages(:fs_accountants_draft_uzmujv14_with_attachment)

    Current.tenant = @tenant
    Current.user = @user
    session[:tenant_id] = @tenant.id
    session[:user_id] = @user.id
    session[:login_expires_at] = Time.current + 1.day
  end

  teardown do
    Current.reset
  end

  test "edit offers only signers who can sign the Fs::MessageDraft" do
    get :edit, params: { message_draft_id: @message_draft.id, object_ids: [@message_draft.form_object.id] }

    assert_response :success
    assert_select "#new_assignments_#{groups(:accountants_user2_group).id}"
    assert_select "#new_assignments_#{groups(:accountants_basic_user).id}", count: 0
    assert_select "#new_assignments_#{groups(:accountants_signers).id}", count: 0
  end

  test "edit keeps already requested signer group so the request can be removed" do
    @tenant.signer_group.signature_requested_from_tag.assign_to_message_object(@message_draft.form_object)

    get :edit, params: { message_draft_id: @message_draft.id, object_ids: [@message_draft.form_object.id] }

    assert_response :success
    assert_select "#new_assignments_#{groups(:accountants_signers).id}"
  end

  test "a personal signature request can be removed when admins can read its tag" do
    recipient = @user.user_group
    tag = @user.signature_requested_from_tag
    form = @message_draft.form_object
    form.add_signature_requested_from_group(recipient)
    tag.mark_readable_by_groups([@tenant.admin_group])
    selection = { message_draft_id: @message_draft.id, object_ids: [form.id] }

    get :edit, params: selection

    assert_response :success
    assert_select "#new_assignments_#{recipient.id}[checked]"
    assert_select "#new_assignments_#{@tenant.admin_group.id}", count: 0

    assignments = { init: { recipient.id.to_s => "+" }, new: { recipient.id.to_s => "-" } }
    patch :update, params: selection.merge(assignments: assignments)

    assert_response :redirect
    assert_not_includes form.tags.reload, tag
    assert_not_includes @message_draft.thread.tags.reload, tag
  end

  test "edit does not offer a personal group that can read an existing recipient's tag" do
    api_connections(:fs_api_connection1).update!(owner: users(:accountants_user4))
    other_group = @owner.user_group
    tag = @user.signature_requested_from_tag
    tag.mark_readable_by_groups([other_group])
    form = @message_draft.form_object
    tag.assign_to_message_object(form)

    get :edit, params: { message_draft_id: @message_draft.id, object_ids: [form.id] }

    assert_response :success
    assert_select "#new_assignments_#{groups(:accountants_basic_user).id}[checked]"
    assert_select "#new_assignments_#{other_group.id}", count: 0
  end

  test "edit rejects an existing recipient whose personal group has another member" do
    form = @message_draft.form_object
    form.assign_tag(@user.signature_requested_from_tag)
    GroupMembership.insert!({ user_id: users(:accountants_user3).id, group_id: @user.user_group.id })

    assert_raises(ActiveRecord::SoleRecordExceeded) do
      get :edit, params: { message_draft_id: @message_draft.id, object_ids: [form.id] }
    end
  end

  test "edit rejects an existing recipient with multiple personal groups" do
    form = @message_draft.form_object
    form.assign_tag(@user.signature_requested_from_tag)
    GroupMembership.insert!({ user_id: @user.id, group_id: groups(:accountants_user3_group).id })

    assert_raises(ActiveRecord::SoleRecordExceeded) do
      get :edit, params: { message_draft_id: @message_draft.id, object_ids: [form.id] }
    end
  end

  test "edit loads the personal and group recipients of selected documents in one query" do
    api_connections(:fs_api_connection1).update!(owner: users(:accountants_user4))
    form = @message_draft.form_object
    form.assign_tag(@user.signature_requested_from_tag)
    form.assign_tag(@tenant.signer_group.signature_requested_from_tag)
    @message_draft.attachments.sole.assign_tag(@owner.signature_requested_from_tag)
    @tenant.association(:signer_group).reset

    assert_queries_match(/FROM "groups" WHERE "groups"."type" = .* AND "groups"."tenant_id" = .* LIMIT/, count: 1) do
      assert_queries_match(/SELECT.*FROM "tags".*JOIN "users".*FROM "message_objects_tags"/, count: 1) do
        get :edit, params: { message_draft_id: @message_draft.id, object_ids: [form.id] }
      end
    end

    assert_response :success
    assert_select "#new_assignments_#{@user.user_group.id}[checked]"
    assert_select "#new_assignments_#{@tenant.signer_group.id}[checked]"
    assert_select "#new_assignments_#{@owner.user_group.id}", count: 0
  end
end
