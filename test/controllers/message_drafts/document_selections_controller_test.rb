require "test_helper"

class MessageDrafts::DocumentSelectionsControllerTest < ActionController::TestCase
  tests MessageDrafts::DocumentSelectionsController

  setup do
    session[:login_expires_at] = Time.now + 1.day
    Current.user = users(:basic)
    session[:user_id] = Current.user.id
  end

  test "redirects valid draft with a single signable object to signature request" do
    message_draft = messages(:ssd_main_draft)

    get :new, params: { message_draft_id: message_draft.id }

    assert_redirected_to edit_message_draft_signature_requests_path(message_draft, object_ids: message_draft.signable_objects.map(&:id))
  end

  test "shows document selection for valid draft with multiple signable objects" do
    message_draft = messages(:ssd_main_general_draft_one)

    get :new, params: { message_draft_id: message_draft.id }

    assert_response :success
    assert_includes response.body, "Dokumenty na podpis"
  end

  test "does not allow signature request on invalid draft with a single signable object" do
    message_draft = messages(:ssd_main_empty_draft)

    get :new, params: { message_draft_id: message_draft.id }

    assert_renders_draft_body(message_draft)
  end

  test "does not allow signing invalid draft with a single signable object" do
    message_draft = messages(:ssd_main_empty_draft)

    get :new, params: { message_draft_id: message_draft.id, next_step: "sign" }

    assert_renders_draft_body(message_draft)
  end

  test "does not allow signature request on invalid draft with multiple signable objects" do
    message_draft = messages(:ssd_main_draft_to_be_signed3_draft)

    get :new, params: { message_draft_id: message_draft.id }

    assert_renders_draft_body(message_draft)
  end

  private

  def assert_renders_draft_body(message_draft)
    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_includes response.body, %(<turbo-stream action="update" target="#{ActionView::RecordIdentifier.dom_id(message_draft, :body)}">)
  end
end
