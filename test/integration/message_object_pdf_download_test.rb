require "test_helper"
require "helpers/auth_helper"

class MessageObjectPdfDownloadTest < ActionDispatch::IntegrationTest
  include AuthHelper
  include ActiveJob::TestHelper

  setup do
    @form = message_objects(:fs_accountants_draft_uzmujv14_form2)
    @form.message.form.update!(pdf_supported: true)
    @form.tenant.enable_feature(:fs_pdf_visualization, force: true)

    mock_omni_auth_with_user(:accountants_basic)
    get "/auth/google_oauth2/callback"
  end

  test "preparing a PDF from the menu swaps in the strip without reloading the page" do
    with_fs_api(->(*, **) { raise Minitest::Assertion, "the request must not wait for the FS API" }) do
      assert_enqueued_with(job: GeneratePdfVisualizationJob) do
        post prepare_pdf_message_message_object_path(@form.message, @form), as: :turbo_stream
      end
    end

    assert_response :success
    assert_select "turbo-stream[action=replace][target=pdf_status_message_object_#{@form.id}]", text: /Pripravujeme PDF/
    assert_select "turbo-stream[action=replace][target=pdf_menu_item_message_object_#{@form.id}]", text: /PDF sa pripravuje/
  end

  test "a form whose PDF does not come from the FS API cannot be prepared" do
    @form.message.form.update!(pdf_supported: false)

    assert_no_enqueued_jobs(only: GeneratePdfVisualizationJob) do
      post prepare_pdf_message_message_object_path(@form.message, @form), as: :turbo_stream
    end
    assert_response :not_found
  end

  test "the thread shows the strip of a PDF being prepared when the user comes back to it" do
    post prepare_pdf_message_message_object_path(@form.message, @form), as: :turbo_stream

    get message_thread_path(@form.message.thread)

    assert_select "div#pdf_status_message_object_#{@form.id}", text: /Pripravujeme PDF/
  end

  test "the menu offers to prepare the PDF until it is ready, then downloads the prepared PDF" do
    get message_thread_path(@form.message.thread)
    assert_select "form[action='#{prepare_pdf_message_message_object_path(@form.message, @form)}'] button", text: /Pripraviť PDF/

    with_fs_api(->(*, **) { "%PDF-prepared" }) do
      perform_enqueued_jobs { post prepare_pdf_message_message_object_path(@form.message, @form), as: :turbo_stream }
    end
    get message_thread_path(@form.message.thread)
    assert_select "a[href='#{download_pdf_message_message_object_path(@form.message, @form)}']", text: /Stiahnuť ako PDF/

    with_fs_api(->(*, **) { raise Minitest::Assertion, "a prepared PDF must not be asked for again" }) do
      get download_pdf_message_message_object_path(@form.message, @form)
    end
    assert_equal "%PDF-prepared", response.body
  end

  private

  def with_fs_api(answer, &block)
    fs_api = Object.new
    fs_api.define_singleton_method(:pdf_visualization, &answer)
    FsEnvironment.fs_client.stub(:api, ->(**) { fs_api }, &block)
  end
end
