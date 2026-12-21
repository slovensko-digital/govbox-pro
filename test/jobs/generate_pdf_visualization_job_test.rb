require "test_helper"

class GeneratePdfVisualizationJobTest < ActiveJob::TestCase
  setup do
    @form = message_objects(:fs_accountants_dphv21_form)
    @form.message.form.update!(pdf_supported: true)
    @form.tenant.enable_feature(:fs_pdf_visualization, force: true)
    @visualization = @form.prepare_pdf!
  end

  test "stores the PDF the FS API made, giving it as long as an export does" do
    fs_api = fs_api_answering { "%PDF-stored" }

    FsEnvironment.fs_client.stub(:api, fs_api) { GeneratePdfVisualizationJob.perform_now(@visualization) }

    assert @visualization.reload.downloadable?
    assert_equal "%PDF-stored", @visualization.content
    assert_equal [ { in_background: true } ], fs_api.calls
  end

  test "a PDF of a form edited while the FS API was making it is not downloadable" do
    fs_api = fs_api_answering do
      @form.message_object_datum.update_column(:blob, "<edited while waiting/>")
      "%PDF-of-old-content"
    end

    FsEnvironment.fs_client.stub(:api, fs_api) { GeneratePdfVisualizationJob.perform_now(@visualization) }

    assert_not @visualization.reload.downloadable?
  end

  test "only a PDF from the FS API is stored, not one rendered from the HTML visualization" do
    @form.message.form.update!(pdf_supported: false)

    @form.stub(:prepare_pdf_visualization_from_html, "%PDF-from-html") do
      GeneratePdfVisualizationJob.perform_now(@visualization)
    end

    assert @visualization.reload.failed?
  end

  test "a form too large for a PDF is remembered as too large and not asked again" do
    fs_api = fs_api_answering { raise Fs::Api::PdfVisualizationTooLarge, "596 kB" }

    FsEnvironment.fs_client.stub(:api, fs_api) do
      perform_enqueued_jobs { GeneratePdfVisualizationJob.perform_later(@visualization) }
    end

    assert @visualization.reload.too_large?
    assert_equal 1, fs_api.calls.size
  end

  test "a busy FS API is asked again when it has a free slot, waiting in the queue instead of in a worker" do
    fs_api = fs_api_answering { raise Fs::Api::PdfVisualizationBusy.new("busy", retry_after: 45) }

    freeze_time do
      FsEnvironment.fs_client.stub(:api, fs_api) { GeneratePdfVisualizationJob.perform_now(@visualization) }

      assert_enqueued_with(job: GeneratePdfVisualizationJob, args: [ @visualization ], at: 45.seconds.from_now)
    end
    assert @visualization.reload.preparing?
  end

  test "an FS API busy on every attempt marks the PDF as failed" do
    fs_api = fs_api_answering { raise Fs::Api::PdfVisualizationBusy.new("busy", retry_after: 30) }

    FsEnvironment.fs_client.stub(:api, fs_api) do
      perform_enqueued_jobs { GeneratePdfVisualizationJob.perform_later(@visualization) }
    end

    assert_equal Fs::Api::PDF_VISUALIZATION_ATTEMPTS, fs_api.calls.size
    assert @visualization.reload.failed?
  end

  test "answers lost to timeouts do not shorten the wait for a free slot" do
    answers = [ -> { raise Fs::Api::PdfVisualizationUnavailable, "Faraday::TimeoutError" } ] * 2
    fs_api = fs_api_answering { (answers.shift || -> { raise Fs::Api::PdfVisualizationBusy.new("busy", retry_after: 30) }).call }

    FsEnvironment.fs_client.stub(:api, fs_api) do
      perform_enqueued_jobs { GeneratePdfVisualizationJob.perform_later(@visualization) }
    end

    assert_equal 2 + Fs::Api::PDF_VISUALIZATION_ATTEMPTS, fs_api.calls.size
    assert @visualization.reload.failed?
  end

  test "an FS API that does not answer is asked again and, still silent after the last attempt, the PDF is marked as failed" do
    fs_api = fs_api_answering { raise Fs::Api::PdfVisualizationUnavailable, "Faraday::TimeoutError" }

    FsEnvironment.fs_client.stub(:api, fs_api) do
      perform_enqueued_jobs { GeneratePdfVisualizationJob.perform_later(@visualization) }
    end

    assert_equal 3, fs_api.calls.size
    assert @visualization.reload.failed?
  end

  test "a PDF finishing after the form was changed and prepared again is not downloadable" do
    fs_api = fs_api_answering do
      @form.message_object_datum.update_column(:blob, "<changed/>")
      @form.reload.prepare_pdf!
      "%PDF-of-old-content"
    end

    FsEnvironment.fs_client.stub(:api, fs_api) { GeneratePdfVisualizationJob.perform_now(@visualization) }

    assert_not @visualization.reload.downloadable?
  end

  test "an unexpected error marks the PDF as failed instead of retrying forever" do
    fs_api = fs_api_answering { raise "Grover: page crashed" }
    reported = []

    Rollbar.stub(:error, ->(error, *) { reported << error }) do
      FsEnvironment.fs_client.stub(:api, fs_api) do
        perform_enqueued_jobs { GeneratePdfVisualizationJob.perform_later(@visualization) }
      end
    end

    assert_equal 1, fs_api.calls.size
    assert @visualization.reload.failed?
    assert_equal [ "Grover: page crashed" ], reported.map(&:message)
  end

  private

  def fs_api_answering(&answer)
    Class.new do
      define_method(:calls) { @calls ||= [] }

      define_method(:pdf_visualization) do |_identifier, _content, **options|
        calls << options
        answer.call
      end
    end.new
  end
end
