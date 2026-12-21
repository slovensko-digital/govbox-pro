require "test_helper"

class PdfVisualizationTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include Turbo::Broadcastable::TestHelper

  setup do
    @form = message_objects(:fs_accountants_dphv21_form)
  end

  test "preparing a PDF remembers the content it is made for and starts the job" do
    visualization = nil

    assert_enqueued_with(job: GeneratePdfVisualizationJob) do
      visualization = @form.prepare_pdf!
    end

    assert visualization.pending?
    assert visualization.current?
  end

  test "preparing again while the PDF is being prepared starts nothing" do
    @form.prepare_pdf!

    assert_no_enqueued_jobs { @form.prepare_pdf! }
  end

  test "a PDF ready for the current content is not prepared again" do
    @form.prepare_pdf!.update!(status: :ready, content: "%PDF")

    assert_no_enqueued_jobs { @form.prepare_pdf! }
  end

  test "a form too large for a PDF is not prepared again" do
    @form.prepare_pdf!.too_large!

    assert_no_enqueued_jobs { @form.prepare_pdf! }
  end

  test "a PDF that failed can be prepared again" do
    @form.prepare_pdf!.failed!

    assert_enqueued_jobs(1) { @form.prepare_pdf! }
  end

  test "a PDF still pending long after its job must have died can be prepared again" do
    @form.prepare_pdf!.update_columns(updated_at: (PdfVisualization::PREPARING_AT_MOST + 1.minute).ago)

    assert_enqueued_jobs(1) { @form.reload.prepare_pdf! }
  end

  test "a PDF made for content the form no longer has is not downloadable" do
    @form.prepare_pdf!.update!(status: :ready, content: "%PDF")

    @form.message_object_datum.update_column(:blob, "<changed/>")

    assert_not @form.reload.pdf_visualization.downloadable?
  end

  test "a prepared PDF is what the object gives as its PDF, without asking the FS API" do
    with_fs_pdf_supported
    @form.prepare_pdf!.update!(status: :ready, content: "%PDF-prepared")

    @form.stub(:prepare_pdf_visualization_from_form, ->(**) { flunk "must not ask the FS API" }) do
      assert_equal "%PDF-prepared", @form.prepare_pdf_visualization
    end
  end

  test "a signed form prepares the PDF of the form inside it, where the export looks for it" do
    with_fs_pdf_supported
    @form.update_columns(is_signed: true)
    inner_form = @form.nested_message_objects.create!(name: "form.xml", mimetype: "application/xml", content: "<x/>")

    assert_equal inner_form, @form.fs_pdf_source
  end

  test "a finished PDF is shown to everyone who has the message open" do
    with_fs_pdf_supported
    visualization = @form.prepare_pdf!

    streams = capture_turbo_stream_broadcasts([ @form, :pdf ]) { visualization.update!(status: :ready, content: "%PDF") }

    assert_equal [ "pdf_status_message_object_#{@form.id}", "pdf_menu_item_message_object_#{@form.id}" ], streams.map { _1["target"] }
    assert_includes streams.first.text, "PDF je pripravené."
  end

  test "a finished PDF of a signed form is shown on the form, not on the form inside it" do
    with_fs_pdf_supported
    @form.update_columns(is_signed: true)
    inner_form = @form.nested_message_objects.create!(name: "form.xml", mimetype: "application/xml", content: "<x/>")
    visualization = inner_form.prepare_pdf!

    streams = capture_turbo_stream_broadcasts([ @form, :pdf ]) { visualization.update!(status: :ready, content: "%PDF") }

    assert_includes streams.map { _1["target"] }, "pdf_status_message_object_#{@form.id}"
  end
  test "two first clicks at the same time do not fail" do
    @form.pdf_visualization
    MessageObject.find(@form.id).prepare_pdf!

    assert_nothing_raised { @form.prepare_pdf! }
  end

  test "two clicks at the same time on a PDF that failed prepare it once" do
    @form.prepare_pdf!.failed!
    first, second = 2.times.map { MessageObject.find(@form.id).tap(&:pdf_visualization) }

    assert_enqueued_jobs 1, only: GeneratePdfVisualizationJob do
      first.prepare_pdf!
      second.prepare_pdf!
    end
  end

  test "starting to prepare a PDF is shown to everyone who has the message open" do
    with_fs_pdf_supported

    streams = capture_turbo_stream_broadcasts([ @form, :pdf ]) { @form.prepare_pdf! }

    assert_includes streams.find { _1["target"] == "pdf_status_message_object_#{@form.id}" }&.text.to_s, "Pripravujeme PDF"
  end

  private

  def with_fs_pdf_supported
    @form.message.form.update!(pdf_supported: true)
    @form.tenant.enable_feature(:fs_pdf_visualization, force: true)
  end
end
