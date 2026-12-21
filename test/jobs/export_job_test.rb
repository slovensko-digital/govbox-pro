require "test_helper"
require "zip"
require "helpers/message_query_helper"
require "helpers/export_preview_helper"

class ExportJobTest < ActiveJob::TestCase
  include MessageQueryHelper
  include ExportPreviewHelper

  test "the summary is built without loading message HTML visualizations" do
    export = pdf_export
    export.update_settings('summary' => true, 'messages' => false)

    entries = nil
    queries = queries_loading_html_visualization { entries = export_entries(export) }

    assert_empty queries
    assert entries.fetch('sumar.xlsx').start_with?('PK')
  end
  test "PDF only export contains nested PDFs and PDF attachments but no original or unsupported files" do
    export = pdf_export
    export.update_settings('originals' => '0', 'message_direction' => 'outbox', 'templates' => { 'default' => '{{ subor.nazov }}' })
    object = message_objects(:fs_accountants_outbox_form)
    nested_pdf(object, name: 'first.pdf', content: '%PDF-first')
    nested_pdf(object, name: 'second.pdf', content: '%PDF-second')
    pdf = attachment(object.message, name: 'attachment.pdf', mimetype: Utils::PDF_MIMETYPE, content: '%PDF-attachment')
    attachment(object.message, name: 'notes.txt', mimetype: 'text/plain', content: 'Not a PDF')

    entries = nil
    assert_enqueued_jobs 2, only: Automation::ApplyRulesForEventJob do
      entries = export_entries(export)
    end
    [object, pdf].each do |downloaded|
      assert_enqueued_with job: Automation::ApplyRulesForEventJob, args: [:message_object_downloaded, downloaded]
    end

    assert_equal({ 'SVDPHv20.pdf' => '%PDF-first', 'SVDPHv20 (1).pdf' => '%PDF-second', 'attachment.pdf' => '%PDF-attachment' }, entries)
    assert_equal export, Notifications::ExportFinished.last.export

    preview_paths = preview_filepaths(export, message_threads: export.message_threads).values.flatten
    assert_equal entries.keys.sort, preview_paths.sort
  end

  test "existing export settings still include originals and PDF attachments are not duplicated" do
    export = pdf_export
    export.update_settings('message_direction' => 'outbox', 'templates' => { 'default' => '{{ subor.nazov }}' })
    object = message_objects(:fs_accountants_outbox_form)
    original_content = asice_with_pdf(object, content: '%PDF-form')
    attachment(object.message, name: 'attachment.pdf', mimetype: Utils::PDF_MIMETYPE, content: '%PDF-attachment')

    assert_equal({ 'SVDPHv20.asice' => original_content, 'SVDPHv20.pdf' => '%PDF-form', 'attachment.pdf' => '%PDF-attachment' }, export_entries(export))
  end

  test "the preview identifies the same file as the ZIP when two threads use the same path" do
    export = pdf_export
    forms = message_objects(:fs_accountants_inbox_form, :fs_accountants_inbox2_form)
    forms.each { |form| nested_pdf(form, name: 'file.pdf', content: "%PDF-#{form.id}") }
    export.update!(message_thread_ids: forms.map { |form| form.thread.id })
    export.update_settings('message_direction' => 'inbox', 'originals' => false, 'templates' => { 'default' => 'report' })

    entries = export_entries(export)
    [:asc, :desc].each do |order|
      preview = preview_filepaths(export, message_threads: export.message_threads.order(id: order))
      forms.each { |form| assert_equal "%PDF-#{form.id}", entries.fetch(preview.fetch(form).sole) }
    end
  end

  test "an attachment named sumar.xlsx survives alongside the export summary" do
    export = pdf_export
    export.update_settings('summary' => true, 'message_direction' => 'outbox', 'pdf' => false, 'templates' => { 'default' => '{{ subor.nazov }}' })
    object = message_objects(:fs_accountants_outbox_form)
    asice_with_pdf(object, content: '%PDF-form')
    sheet = attachment(object.message, name: 'sumar.xlsx', mimetype: 'application/octet-stream', content: 'attachment bytes')

    preview = preview_filepaths(export, message_threads: export.message_threads)
    assert_equal ['sumar (1).xlsx'], preview.fetch(sheet)
    entries = export_entries(export)
    assert_equal 'attachment bytes', entries.fetch('sumar (1).xlsx')
    assert entries.fetch('sumar.xlsx').start_with?('PK')
  end

  test "original only export does not include PDF visualizations" do
    export = pdf_export
    export.update_settings('pdf' => '0', 'message_direction' => 'outbox', 'templates' => { 'default' => '{{ subor.nazov }}' })
    object = message_objects(:fs_accountants_outbox_form)
    original_content = asice_with_pdf(object, content: '%PDF-form')

    assert_equal({ 'SVDPHv20.asice' => original_content }, export_entries(export))
  end

  test "PDF only export writes generated visualizations" do
    export = pdf_export
    export.update_settings('originals' => '0', 'templates' => { 'default' => '{{ subor.nazov }}' })
    object = message_objects(:fs_accountants_outbox_xml_form)
    job = ExportJob.new
    buffer = object.stub(:downloadable_as_pdf?, true) do
      object.stub(:prepare_pdf_visualization, '%PDF-generated') do
        ::Zip::OutputStream.write_buffer do |zip|
          job.write_object(object, export: export, zip: zip, used_paths: Set.new)
        end
      end
    end

    ::Zip::File.open_buffer(buffer) do |zip|
      assert_equal ['SVDPHv20.pdf'], zip.entries.map(&:name)
      assert_equal '%PDF-generated', zip.read('SVDPHv20.pdf')
    end
  end

  test "an excluded message cannot fail the export when its PDF renderer fails" do
    export = pdf_export
    export.update_settings('originals' => false, 'default' => false)
    object = message_objects(:fs_accountants_outbox_xml_form)
    object.stub(:downloadable_as_pdf?, true) do
      object.stub(:prepare_pdf_visualization, nil) do
        ::Zip::OutputStream.write_buffer do |zip|
          paths = []
          ExportJob.new.write_object(object, export: export, zip: zip, used_paths: paths)
          assert_empty paths
        end
      end
    end
  end

  test "thread title with slash is replaced with dash in ZIP entry path" do
    thread = message_threads(:fs_accountants_thread1)
    thread.update!(title: "DPH/2025/Q1")

    export = Export.create!(
      user: users(:accountants_basic),
      message_thread_ids: [thread.id],
      settings: { "default" => "1", "templates" => { "default" => "{{ vlakno.nazov }}/{{ subor.nazov }}" } }
    )

    object = message_objects(:fs_accountants_outbox_form)
    file_paths = []
    path = ExportJob.new.export_object_filepath(object, export: export, other_file_names: file_paths)

    parts = path.split("/")
    assert_equal "DPH-2025-Q1", parts.first, "Slash in thread title should produce dash, not extra directory level"
    assert_equal 2, parts.length, "Path should have exactly 2 segments (sanitized title / filename)"
  end

  test "filtered_messages with date range only yields messages within range" do
    thread = message_threads(:fs_accountants_thread1)
    outbox_message = messages(:fs_accountants_thread1_outbox_message)
    past_date = (outbox_message.delivered_at.to_date - 1.year).iso8601

    export = Export.create!(
      user: users(:accountants_basic),
      message_thread_ids: [thread.id],
      settings: { "messages" => true, "default" => true, "delivered_at_to" => past_date }
    )

    messages = export.message_threads.flat_map { |t| export.filtered_messages(t).to_a }
    assert_not_includes messages, outbox_message, "Messages after 'to' date should be excluded"
  end

  test "filtered_messages with from date after all messages returns empty set" do
    thread = message_threads(:fs_accountants_thread1)
    future_date = (Date.today + 1.year).iso8601

    export = Export.create!(
      user: users(:accountants_basic),
      message_thread_ids: [thread.id],
      settings: { "messages" => true, "default" => true, "delivered_at_from" => future_date }
    )

    messages = export.message_threads.flat_map { |t| export.filtered_messages(t).to_a }
    assert_empty messages, "No messages should match a from date in the future"
  end

  test "vlakno.nazov appears in ZIP file path when used in template" do
    thread = message_threads(:fs_accountants_thread1)
    export = Export.create!(
      user: users(:accountants_basic),
      message_thread_ids: [thread.id],
      settings: { "default" => "1", "templates" => { "default" => "{{ vlakno.nazov }}/{{ subor.nazov }}" } }
    )

    object = message_objects(:fs_accountants_outbox_form)
    file_paths = []
    path = ExportJob.new.export_object_filepath(object, export: export, other_file_names: file_paths)
    assert path.start_with?("#{thread.title}/"), "Expected path to start with thread title, got: #{path}"
  end

  test "a nested PDF after a skipped one does not take the name the skipped list points at" do
    export = pdf_export
    export.update_settings('originals' => false)
    object = message_objects(:fs_accountants_outbox_form)
    failing = object.nested_message_objects.create!(name: "form.xml", mimetype: "application/x-eform-xml",
                                                    content: "<x/>")
    following = nested_pdf(object, name: "second.pdf", content: "%PDF-2")
    pdf_path = ExportJob.new.export_object_filepath(object, export: export, other_file_names: [], pdf: true)
    zip = nil

    reported_errors do
      failing.stub(:downloadable_as_pdf?, true) do
        failing.stub(:prepare_pdf_visualization, nil) do
          object.stub(:nested_message_objects, [ failing, following ]) do
            zip = ::Zip::OutputStream.write_buffer do |stream|
              ExportJob.new.write_object(object, export: export, zip: stream, used_paths: Set.new)
            end
          end
        end
      end
    end

    assert_equal [ pdf_path ], export.skipped_pdf_paths
    assert_equal [ pdf_path.sub(/\.pdf\z/, " (1).pdf") ], zip_entry_names(zip)
  end

  test "a PDF that raises is left out instead of retrying the whole export forever" do
    export = pdf_export
    export.update_settings('originals' => false)
    object = message_objects(:fs_accountants_outbox_form)
    error = RuntimeError.new("Grover: page crashed")

    reported = reported_errors do
      object.stub(:nested_message_objects, []) do
        object.stub(:downloadable_as_pdf?, true) do
          object.stub(:prepare_pdf_visualization, ->(**) { raise error }) do
            ::Zip::OutputStream.write_buffer do |zip|
              ExportJob.new.write_object(object, export: export, zip: zip, used_paths: Set.new)
            end
          end
        end
      end
    end

    assert_equal 1, export.skipped_pdf_paths.size
    assert_equal [ error ], reported
  end

  test "a PDF the FS API refuses to make is left out and listed instead of failing the whole export" do
    export = pdf_export
    export.update_settings('originals' => false)
    object = fs_pdf_supported_form
    fs_api = unavailable_fs_api
    zip = nil

    reported = reported_errors do
      FsEnvironment.fs_client.stub :api, fs_api do
        zip = ::Zip::OutputStream.write_buffer do |stream|
          ExportJob.new.write_object(object, export: export, zip: stream, used_paths: Set.new)
        end
      end
    end

    assert_empty zip_entry_names(zip), "Nothing should be written for a PDF we never got"
    assert_equal [ ExportJob.new.export_object_filepath(object, export: export, other_file_names: [], pdf: true) ], export.skipped_pdf_paths
    assert_equal [ ExportJob::PdfVisualizationFailed ], reported.map(&:class)
    assert_equal [ { in_background: true } ], fs_api.calls, "An export has no one waiting on it, so it may wait for the FS API"
  end

  test "an export takes a PDF already stored for the form instead of asking the FS API" do
    export = pdf_export
    export.update_settings('originals' => false)
    object = fs_pdf_supported_form
    object.prepare_pdf!.update!(status: :ready, content: "%PDF-stored")
    fs_api = unavailable_fs_api
    zip = nil

    FsEnvironment.fs_client.stub :api, fs_api do
      zip = ::Zip::OutputStream.write_buffer do |stream|
        ExportJob.new.write_object(object, export: export, zip: stream, used_paths: Set.new)
      end
    end

    assert_empty fs_api.calls
    assert_equal [ "%PDF-stored" ], zip_entry_contents(zip)
  end

  test "a PDF prepared before is still exported after the FS API went down" do
    export = pdf_export
    export.update_settings('originals' => false)
    object = fs_pdf_supported_form
    object.prepare_pdf!.update!(status: :ready, content: "%PDF-stored")
    fs_api = down_fs_api
    job = ExportJob.new
    job.instance_variable_set(:@fs_api_outages, ExportJob::FS_API_OUTAGE_AFTER)
    zip = nil

    FsEnvironment.fs_client.stub :api, fs_api do
      zip = ::Zip::OutputStream.write_buffer do |stream|
        job.write_object(object, export: export, zip: stream, used_paths: Set.new)
      end
    end

    assert_equal [ "%PDF-stored" ], zip_entry_contents(zip)
    assert_empty export.skipped_pdf_paths
    assert_empty fs_api.calls
  end

  test "an export asks the FS API again when the stored PDF was made for older content" do
    export = pdf_export
    export.update_settings('originals' => false)
    object = fs_pdf_supported_form
    object.prepare_pdf!.update!(status: :ready, content: "%PDF-old")
    object.message_object_datum.update_column(:blob, "<changed/>")
    object.reload
    fs_api = unavailable_fs_api

    reported_errors do
      FsEnvironment.fs_client.stub :api, fs_api do
        ::Zip::OutputStream.write_buffer do |stream|
          ExportJob.new.write_object(object, export: export, zip: stream, used_paths: Set.new)
        end
      end
    end

    assert_equal 1, fs_api.calls.size
  end

  test "an export waits out a busy FS API and asks again, as nobody is waiting on it" do
    export = pdf_export
    export.update_settings('originals' => false)
    object = fs_pdf_supported_form
    answers = [ -> { raise Fs::Api::PdfVisualizationBusy.new("busy", retry_after: 7) }, -> { raise Fs::Api::PdfVisualizationBusy.new("busy", retry_after: 3) }, -> { "%PDF-after-waiting" } ]
    fs_api = Class.new do
      define_method(:pdf_visualization) { |*, **| answers.shift.call }
    end.new
    job = ExportJob.new
    slept = []
    zip = nil

    FsEnvironment.fs_client.stub :api, fs_api do
      job.stub(:sleep, ->(seconds) { slept << seconds }) do
        zip = ::Zip::OutputStream.write_buffer do |stream|
          job.write_object(object, export: export, zip: stream, used_paths: Set.new)
        end
      end
    end

    assert_equal [ 7, 3 ], slept
    assert_equal [ "%PDF-after-waiting" ], zip_entry_contents(zip)
    assert_empty export.skipped_pdf_paths
  end

  test "an FS API busy on every attempt leaves the form out and counts as unavailable" do
    export = pdf_export
    fs_api = Class.new do
      def calls = @calls ||= []

      def pdf_visualization(*, **options)
        calls << options
        raise Fs::Api::PdfVisualizationBusy.new("busy", retry_after: 30)
      end
    end.new
    job = ExportJob.new

    reported = reported_errors do
      job.stub(:sleep, nil) { export_pdfs(export, fs_api, times: 1, job: job) }
    end

    assert_equal Fs::Api::PDF_VISUALIZATION_ATTEMPTS, fs_api.calls.size
    assert_equal 1, export.skipped_pdf_paths.size
    assert_equal [ Fs::Api::PdfVisualizationBusy ], reported.map(&:class)
    assert_equal 1, job.instance_variable_get(:@fs_api_outages)
  end

  test "an FS API unavailable again and again stops the export waiting on it for the rest of its forms" do
    export = pdf_export
    fs_api = down_fs_api

    reported = reported_errors do
      export_pdfs(export, fs_api, times: ExportJob::FS_API_OUTAGE_AFTER + 2)
    end

    assert_equal ExportJob::FS_API_OUTAGE_AFTER, fs_api.calls.size
    assert_equal ExportJob::FS_API_OUTAGE_AFTER + 2, export.skipped_pdf_paths.size
    assert_equal [ Fs::Api::PdfVisualizationUnavailable ] * ExportJob::FS_API_OUTAGE_AFTER, reported.map(&:class),
                 "Forms skipped after the outage are not reported one by one"
  end

  test "a form too large to visualize is listed without counting as an FS API outage or an error" do
    export = pdf_export
    too_large = Class.new do
      def calls = @calls ||= []

      def pdf_visualization(*, **options)
        calls << options
        raise Fs::Api::PdfVisualizationTooLarge, "596 kB"
      end
    end.new

    reported = reported_errors { export_pdfs(export, too_large, times: ExportJob::FS_API_OUTAGE_AFTER + 1) }

    assert_equal ExportJob::FS_API_OUTAGE_AFTER + 1, too_large.calls.size, "a large form says nothing about the next one"
    assert_equal ExportJob::FS_API_OUTAGE_AFTER + 1, export.skipped_pdf_paths.size
    assert_empty reported
  end

  test "an export with a PDF it could not make still finishes and keeps the list of skipped PDFs" do
    object = fs_pdf_supported_form
    export = Export.create!(user: users(:accountants_basic), message_thread_ids: [ object.message.thread.id ],
                            settings: { "messages" => true, "pdf" => "1", "default" => "1" })

    reported_errors do
      FsEnvironment.fs_client.stub :api, unavailable_fs_api do
        assert_difference -> { Notifications::ExportFinished.count }, 1 do
          ExportJob.perform_now(export)
        end
      end
    end

    assert File.exist?(export.storage_path)
    assert_equal 1, export.reload.skipped_pdf_paths.size
  ensure
    FileUtils.rm_f(export.storage_path) if export
  end

  test "an export that exhausts its retries tells the user instead of going silent" do
    export = pdf_export

    assert_difference -> { Notifications::ExportFailed.count }, 1 do
      ExportJob.new(export).send(:run_after_discard_procs, StandardError.new("boom"))
    end

    assert_equal export, Notifications::ExportFailed.last.export
  end

  test "a queued export keeps waiting for a slot instead of spending its failure budget" do
    assert_equal "GoodJob::ActiveJobExtensions::Concurrency::ConcurrencyExceededError",
                 handler_for(ExportJob, GoodJob::ActiveJobExtensions::Concurrency::ConcurrencyExceededError),
                 "Broadening our retry to StandardError would shadow GoodJob's concurrency back-off"
  end

  test "a nested object the export template skips does not abandon the nested objects after it" do
    export = pdf_export
    export.update_settings('originals' => false)
    object = message_objects(:fs_accountants_outbox_form)
    nested_pdf(object, name: "first.pdf", content: "%PDF-1")
    nested_pdf(object, name: "second.pdf", content: "%PDF-2")
    file_paths = []
    job = ExportJob.new

    paths = [ nil, "second.pdf" ]
    job.stub(:export_object_filepath, ->(*, **) { paths.shift }) do
      ::Zip::OutputStream.write_buffer do |zip|
        job.write_object(object, export: export, zip: zip, used_paths: file_paths)
      end
    end

    assert_equal ["second.pdf"], file_paths, "Skipping one nested object must not drop the rest"
  end

  test "thread_title column appears in summary XLSX headers" do
    thread = message_threads(:fs_accountants_thread1)
    export = Export.create!(
      user: users(:accountants_basic),
      message_thread_ids: [thread.id],
      settings: { "summary" => true, "messages" => true, "default" => true }
    )

    xlsx_bytes = nil
    ::Zip::OutputStream.write_buffer do |zip|
      ExportJob.new.prepare_summary(export: export, zip: zip)
      zip.put_next_entry("dummy")
      zip.write("x")
    end

    messages = export.message_threads.flat_map { |t| export.filtered_messages(t).to_a }
    headers = messages.flat_map(&:export_summary).map(&:keys).flatten.uniq
    assert_includes headers, :thread_title
  end

  test "prepare_summary with message_direction 'outbox' only includes outbox rows" do
    thread = message_threads(:fs_accountants_thread1)
    export = Export.create!(
      user: users(:accountants_basic),
      message_thread_ids: [thread.id],
      settings: { "summary" => true, "message_direction" => "outbox" }
    )

    messages = export.message_threads.flat_map { |t| export.filtered_messages(t).to_a }
    assert messages.all?(&:outbox), "Expected only outbox messages in filtered result"
    assert_equal thread.messages.outbox.count, messages.count
  end

  test "prepare_summary with message_direction 'inbox' only includes inbox rows" do
    thread = message_threads(:fs_accountants_thread1)
    export = Export.create!(
      user: users(:accountants_basic),
      message_thread_ids: [thread.id],
      settings: { "summary" => true, "message_direction" => "inbox" }
    )

    messages = export.message_threads.flat_map { |t| export.filtered_messages(t).to_a }
    assert messages.none?(&:outbox), "Expected only inbox messages in filtered result"
    assert_equal thread.messages.inbox.count, messages.count
  end

  test "prepare_summary with message_direction 'all' includes all messages" do
    thread = message_threads(:fs_accountants_thread1)
    export = Export.create!(
      user: users(:accountants_basic),
      message_thread_ids: [thread.id],
      settings: { "summary" => true, "message_direction" => "all" }
    )

    messages = export.message_threads.flat_map { |t| export.filtered_messages(t).to_a }
    assert_equal thread.messages.count, messages.count
  end

  test "generates export file names according to settings" do
    export = Export.create(
      user: users(:accountants_basic),
      message_thread_ids: [
        message_threads(:fs_accountants_thread1).id
      ],
      settings: { "pdf" => "1", "by_type" => { "ED.DeliveryReport" => "1" }, "default" => "1", "templates" => { "default" => "{{ schranka.oficialny_nazov }}/{{ vlakno.obdobie }}_{{ subor.nazov }}", "ED.DeliveryReport" => "{{ schranka.oficialny_nazov }}/{{ schranka.oficialny_nazov }}_{{ vlakno.obdobie }}_potvrdenie" } }
    )

    outbox_message = messages(:fs_accountants_thread1_outbox_message)
    inbox_message = messages(:fs_accountants_thread1_inbox_message)

    file_paths = []

    file_paths << ExportJob.new.export_object_filepath(outbox_message.form_object, export: export, other_file_names: file_paths, pdf: false)
    assert_equal "Accountants main FS/Q22025_SVDPHv20.asice", file_paths.last
    file_paths << ExportJob.new.export_object_filepath(outbox_message.form_object, export: export, other_file_names: file_paths, pdf: true)
    assert_equal "Accountants main FS/Q22025_SVDPHv20.pdf", file_paths.last

    file_paths << ExportJob.new.export_object_filepath(inbox_message.form_object, export: export, other_file_names: file_paths, pdf: false)
    assert_equal "Accountants main FS/Accountants main FS_Q22025_potvrdenie.asice", file_paths.last
    file_paths << ExportJob.new.export_object_filepath(inbox_message.form_object, export: export, other_file_names: file_paths, pdf: true)
    assert_equal "Accountants main FS/Accountants main FS_Q22025_potvrdenie.pdf", file_paths.last
  end

  test "generates export file names according to settings and handles duplicate names" do
    export = Export.create(
      user: users(:accountants_basic),
      message_thread_ids: [
        message_threads(:fs_accountants_thread1).id
      ],
      settings: { "pdf" => "1", "by_type" => { "ED.DeliveryReport" => "1" }, "default" => "1", "templates" => { "default" => "{{ schranka.oficialny_nazov }}/{{ vlakno.obdobie }}", "ED.DeliveryReport" => "{{ schranka.oficialny_nazov }}/{{ vlakno.obdobie }}" } }
    )

    outbox_message = messages(:fs_accountants_thread1_outbox_message)
    inbox_message = messages(:fs_accountants_thread1_inbox_message)

    file_paths = []

    file_paths << ExportJob.new.export_object_filepath(outbox_message.form_object, export: export, other_file_names: file_paths, pdf: false)
    assert_equal "Accountants main FS/Q22025.asice", file_paths.last
    file_paths << ExportJob.new.export_object_filepath(outbox_message.form_object, export: export, other_file_names: file_paths, pdf: true)
    assert_equal "Accountants main FS/Q22025.pdf", file_paths.last

    file_paths << ExportJob.new.export_object_filepath(inbox_message.form_object, export: export, other_file_names: file_paths, pdf: false)
    assert_equal "Accountants main FS/Q22025 (1).asice", file_paths.last
    file_paths << ExportJob.new.export_object_filepath(inbox_message.form_object, export: export, other_file_names: file_paths, pdf: true)
    assert_equal "Accountants main FS/Q22025 (1).pdf", file_paths.last
  end

  test "generates export file names according to settings and handles special characters" do
    export = Export.create(
      user: users(:accountants_basic),
      message_thread_ids: [
        message_threads(:fs_accountants_thread1).id
      ],
      settings: { "pdf" => "1", "by_type" => { "ED.DeliveryReport" => "1" }, "default" => "1", "templates" => { "default" => "{{ schranka.oficialny_nazov }}/{{ subor.nazov }}", "ED.DeliveryReport" => "{{ schranka.oficialny_nazov }}/{{ subor.nazov }}" } }
    )

    message = messages(:ssd_main_draft_to_be_signed3_draft_two)

    file_paths = []

    file_paths << ExportJob.new.export_object_filepath(message.objects.first, export: export, other_file_names: file_paths, pdf: false)
    assert_equal "SSD main/1234-Rozh_o_pokute_§155_ods.1_písm.g)_no.asice", file_paths.last
    file_paths << ExportJob.new.export_object_filepath(message.objects.first, export: export, other_file_names: file_paths, pdf: true)
    assert_equal "SSD main/1234-Rozh_o_pokute_§155_ods.1_písm.g)_no.pdf", file_paths.last

    file_paths << ExportJob.new.export_object_filepath(message.objects.second, export: export, other_file_names: file_paths, pdf: false)
    assert_equal "SSD main/MyString", file_paths.last
    file_paths << ExportJob.new.export_object_filepath(message.objects.second, export: export, other_file_names: file_paths, pdf: true)
    assert_equal "SSD main/MyString.pdf", file_paths.last

    file_paths << ExportJob.new.export_object_filepath(message.objects.last, export: export, other_file_names: file_paths, pdf: false)
    assert_equal "SSD main/1234-Rozh_o_pokute_§155_ods.1_písm.g)_no (1).asice", file_paths.last
    file_paths << ExportJob.new.export_object_filepath(message.objects.last, export: export, other_file_names: file_paths, pdf: true)
    assert_equal "SSD main/1234-Rozh_o_pokute_§155_ods.1_písm.g)_no (1).pdf", file_paths.last
  end

  def zip_entry_contents(buffer)
    entries = []
    Zip::File.open_buffer(buffer.string) { |zip| zip.each { |entry| entries << entry.get_input_stream.read } }
    entries
  end

  def zip_entry_names(buffer)
    Zip::File.open_buffer(buffer.string).entries.map(&:name)
  end

  def fs_pdf_supported_form
    message_objects(:fs_accountants_dphv21_form).tap do |object|
      object.message.form.update!(pdf_supported: true)
      object.message.tenant.enable_feature(:fs_pdf_visualization, force: true)
    end
  end

  def unavailable_fs_api
    Class.new do
      def calls = @calls ||= []

      def pdf_visualization(_identifier, _content, **options)
        calls << options
        nil
      end
    end.new
  end

  def export_pdfs(export, fs_api, times:, job: ExportJob.new)
    object = fs_pdf_supported_form
    used_paths = Set.new

    FsEnvironment.fs_client.stub :api, fs_api do
      ::Zip::OutputStream.write_buffer do |zip|
        times.times { job.write_object(object, export: export, zip: zip, used_paths: used_paths) }
      end
    end
  end

  def down_fs_api
    Class.new do
      def calls = @calls ||= []

      def pdf_visualization(_identifier, _content, **options)
        calls << options
        raise Fs::Api::PdfVisualizationUnavailable, "busy"
      end
    end.new
  end

  def reported_errors
    reported = []
    Rollbar.stub(:error, ->(error, *) { reported << error }) { yield }
    reported
  end

  def handler_for(job, error)
    job.rescue_handlers.reverse.find { |klass, _| error <= Object.const_get(klass) }.first
  end

  # nested_message_objects has no fixtures, so these are real rows on a fixture's parent.
  def nested_pdf(object, name:, content:)
    object.nested_message_objects.create!(name: name, mimetype: Utils::PDF_MIMETYPE, content: content)
  end

  def pdf_export
    Export.create!(
      user: users(:accountants_basic),
      message_thread_ids: [message_threads(:fs_accountants_thread1).id],
      settings: { "messages" => true, "pdf" => "1", "default" => "1" }
    )
  end

  def attachment(message, name:, mimetype:, content:)
    object = message.objects.create!(name: name, mimetype: mimetype, object_type: 'ATTACHMENT')
    object.create_message_object_datum!(blob: content)
    object
  end

  def asice_with_pdf(object, content:)
    bytes = ::Zip::OutputStream.write_buffer do |zip|
      zip.put_next_entry('form.pdf')
      zip.write(content)
    end.string.b
    object.create_message_object_datum!(blob: bytes)
    bytes
  end

  def export_entries(export)
    ExportJob.new.perform(export)
    ::Zip::File.open(export.storage_path) do |zip|
      zip.entries.to_h { |entry| [entry.name, entry.get_input_stream.read] }
    end
  ensure
    FileUtils.rm_f(export.storage_path)
  end
end
