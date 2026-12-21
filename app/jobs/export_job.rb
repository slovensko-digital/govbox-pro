require 'axlsx'

class ExportJob < ApplicationJob
  include GoodJob::ActiveJobExtensions::Concurrency

  SUMMARY_PATH = 'sumar.xlsx'

  REPLACEMENT_MAPPINGS = {
    "{{ schranka.nazov }}" => -> (o) { sanitize_path_component(o.message.thread.box.name) },
    "{{ schranka.oficialny_nazov }}" => -> (o) { sanitize_path_component(o.message.thread.box.official_name) },
    "{{ schranka.export_nazov }}" => -> (o) { sanitize_path_component(o.message.export_metadata_box_name.presence || o.message.thread.box.export_name) },
    "{{ schranka.dic }}" => -> (o) { o.message.thread.box.settings["dic"] },
    "{{ vlakno.id }}" => ->(o) { o.message.thread.id },
    "{{ vlakno.nazov }}" => ->(o) { sanitize_path_component(o.message.thread.title) },
    "{{ vlakno.obdobie }}" => ->(o) { sanitize_path_component(o.message.thread.metadata["period"]) if o.message.thread.metadata&.dig("period") },
    "{{ vlakno.formular }}" => ->(o) { sanitize_path_component(form_name(o)) },
    "{{ vlakno.formular_bez_verzie }}" => ->(o) { sanitize_path_component(form_name(o, include_version: false)) },
    "{{ vlakno.datum_podania }}" => ->(o) { o.message.thread.messages.outbox&.first&.delivered_at&.to_date },
    "{{ vlakno.datum_dorucenia }}" => ->(o) { o.message.delivered_at.to_date },
    "{{ sprava.id }}" => ->(o) { o.message.id },
    "{{ subor.nazov }}" => ->(o) { sanitize_path_component(MessageObjectHelper.displayable_name(o)) }
  }.freeze

  good_job_concurrency_rule(
    label: "ExportJob",
    apply_label: true,
    perform_limit: 2
  )

  class PdfVisualizationFailed < StandardError
  end

  FS_API_OUTAGE_AFTER = 3

  after_discard do |job, _error|
    export = job.arguments.first
    export.update_columns(failed_at: Time.current, updated_at: Time.current)
    cleanup_parts(export, reset_finalized: true)
    FileUtils.rm_f("#{export.storage_path}.tmp")
    export.user.notifications.create!(type: Notifications::ExportFailed, export: export)
  end

  queue_as :default

  THREADS_PER_BATCH = 25

  def perform(export, offset: 0, batch_size: THREADS_PER_BATCH)
    # A discarded chunk retried from the GoodJob dashboard would finish the export without the chunks before it
    return if export.failed_at?
    return finalize_export(export) if export.finalized_at?

    if export.settings['messages']
      thread_ids = export.message_thread_ids.uniq.sort
      batch_ids = thread_ids[offset, batch_size] || []
      build_part(export, batch_ids, offset) if batch_ids.any?

      return ExportJob.set(job_context: :medium).perform_later(export, offset: offset + batch_size, batch_size: batch_size) if offset + batch_size < thread_ids.size
    end

    finalize_export(export)
  end

  def write_object(object, export:, zip:, used_paths:)
    written = false
    each_object_file(object, export: export, used_paths: used_paths) do |path, source, render_pdf|
      content = render_pdf ? pdf_visualization(source, export: export, file_path: path) : source.content
      next if render_pdf && content.nil?

      zip.put_next_entry(path)
      zip.write(content)
      written = true
    end
    written
  end

  def pdf_visualization(object, export:, file_path:)
    if @fs_api_outages.to_i >= FS_API_OUTAGE_AFTER && object.fs_pdf_visualization_supported?
      return object.prepared_pdf_visualization || skip_pdf_visualization(export: export, file_path: file_path)
    end

    busy_answers = 0
    begin
      object.prepare_pdf_visualization(in_background: true) ||
        skip_pdf_visualization(export: export, file_path: file_path, error: PdfVisualizationFailed.new(pdf_visualization_failure(object)))
    rescue Fs::Api::PdfVisualizationBusy => error
      busy_answers += 1
      raise if busy_answers >= Fs::Api::PDF_VISUALIZATION_ATTEMPTS

      sleep(error.retry_after) # nobody waits on an export
      retry
    end
  rescue Fs::Api::PdfVisualizationTooLarge
    skip_pdf_visualization(export: export, file_path: file_path)
  rescue Fs::Api::PdfVisualizationUnavailable => error
    @fs_api_outages = @fs_api_outages.to_i + 1
    skip_pdf_visualization(export: export, file_path: file_path, error: error)
  rescue StandardError => error
    skip_pdf_visualization(export: export, file_path: file_path, error: error)
  end

  def skip_pdf_visualization(export:, file_path:, error: nil)
    Rollbar.error(error, file_path: file_path) if error
    export.skipped_pdf_paths << file_path
    nil
  end

  def pdf_visualization_failure(object)
    "Unable to prepare PDF visualization for #{object.class.name} ID #{object.id}"
  end

  # [[thread, [[message, [[object, paths], ...]], ...]], ...] in the order of the ZIP. Messages are
  # loaded without their HTML visualizations, so previewing thousands of them stays cheap.
  def preview(export, message_threads:)
    used_paths = reserved_paths(export)
    each_thread_with_messages(export, message_threads: message_threads, html_visualization: false).map do |thread, messages|
      [thread, messages.map do |message|
        [message, message.objects.sort_by(&:id).map do |object|
          [object, each_object_file(object, export: export, used_paths: used_paths).map { |path, _, _| path }]
        end]
      end]
    end
  end

  def export_object_filepath(object, export:, pdf: false, other_file_names: [])
    thread = object.message.thread
    type = object.message.message_type
    settings = export.settings
    form = thread.box.export_form(thread)&.slug if settings['by_form'].present?
    default_template = settings.dig("templates", "default").presence || Export::DEFAULT_TEMPLATE

    if settings.dig('by_type', type).present?
      template = settings.dig("templates", type).presence || default_template
    elsif settings.dig('by_form', form).present?
      template = settings.dig("templates", form).presence || default_template
    elsif settings['default'].present?
      template = default_template
    else
      return nil
    end

    out = template.dup
    REPLACEMENT_MAPPINGS.each do |key, value_function|
      out.gsub!(key) { value_function.call(object) }
    end

    out.gsub!(/\.\.\//, '')
    base = out.sub(/^\/+/, '')
    original_extension = File.extname(MessageObjectHelper.displayable_name(object))
    extension = pdf ? '.pdf' : original_extension
    path_without_extension = base.delete_suffix(original_extension)
    path = "#{path_without_extension}#{extension}"
    suffix = 0
    while other_file_names.include?(path)
      suffix += 1
      path = "#{path_without_extension} (#{suffix})#{extension}"
    end
    path
  end

  def self.form_name(object, include_version: true)
    thread = object.message.thread
    thread.box.export_form(thread)&.short_name(include_version: include_version)
  end

  def self.sanitize_path_component(value)
    value.to_s.gsub("/", "-").gsub("\\", "-")
  end

  def prepare_summary(export:, zip:)
    messages = export.message_threads.flat_map { |t| export.filtered_messages(t).without_html_visualization.to_a }

    headers = messages
              .flat_map(&:export_summary)
              .map(&:keys)
              .flatten
              .uniq

    Axlsx::Package.new do |p|
      p.workbook.add_worksheet(name: "Sumár") do |sheet|
        sheet.add_row(headers)

        messages.each do |message|
          row_hash = message.export_summary
          row = headers.map do |h|
            v = row_hash[h]
            v.nil? ? nil : v.to_s
          end
          sheet.add_row(row)
        end
      end

      zip.put_next_entry(SUMMARY_PATH)
      zip.write(p.to_stream.read)
    end
  end

  private

  def reserved_paths(export)
    export.settings['summary'] ? Set[SUMMARY_PATH] : Set.new
  end

  def each_object_file(object, export:, used_paths:)
    return enum_for(__method__, object, export: export, used_paths: used_paths) unless block_given?

    originals = export.settings_object.originals
    if originals
      path = export_object_filepath(object, export: export, other_file_names: used_paths)
      return unless path
      yield path, object, false
      used_paths << path
    end
    return unless export.settings['pdf']
    return if originals && object.pdf?

    sources = object.nested_message_objects.sort_by(&:id).presence || [object]
    sources.each do |source|
      next unless source.pdf? || source.downloadable_as_pdf?

      path = export_object_filepath(object, export: export, pdf: true, other_file_names: used_paths)
      next unless path
      yield path, source, !source.pdf?
      used_paths << path
    end
  end

  # The export itself renders PDFs from HTML visualizations, so only the preview leaves them out.
  def each_thread_with_messages(export, message_threads:, html_visualization: true)
    return enum_for(__method__, export, message_threads: message_threads, html_visualization: html_visualization) unless block_given?
    return unless export.settings['messages']

    message_threads.reorder(:id).each do |thread|
      messages = export.filtered_messages(thread).includes(:objects).order(:delivered_at, :id)
      yield thread, (html_visualization ? messages : messages.without_html_visualization)
    end
  end

  def each_export_object(export, message_threads: export.message_threads)
    each_thread_with_messages(export, message_threads: message_threads) do |_thread, messages|
      messages.each do |message|
        message.objects.sort_by(&:id).each { |object| yield object }
      end
    end
  end

  def parts_dir(export)
    Rails.root.join("storage", "exports", "tmp", "export-#{export.id}").to_s
  end

  def part_path(export, offset)
    File.join(parts_dir(export), "part-#{offset}.zip")
  end

  def cleanup_parts(export, reset_finalized: false)
    FileUtils.rm_rf(parts_dir(export))
    updates = {}
    updates[:parts] = {} if export.parts.any?
    updates[:finalized_at] = nil if reset_finalized && export.finalized_at?
    export.update_columns(updates.merge(updated_at: Time.current)) if updates.any?
  end

  def build_part(export, batch_ids, offset)
    part_path = part_path(export, offset)
    tmp_path = "#{part_path}.tmp"
    FileUtils.mkdir_p(File.dirname(part_path))

    used_paths = reserved_paths(export)
    earlier_parts = export.parts.select { |part_offset, _| part_offset.to_i < offset }.values
    earlier_parts.each { |part| used_paths.merge(part["file_paths"] || []) }
    seed_count = used_paths.size
    object_ids = []
    export.skipped_pdf_paths = []
    # An FS API found unavailable in an earlier chunk is not waited on again in this one
    @fs_api_outages = earlier_parts.map { |part| part["fs_api_outages"].to_i }.max.to_i

    ::Zip::OutputStream.open(tmp_path) do |zip|
      each_export_object(export, message_threads: export.message_threads.where(id: batch_ids)) do |object|
        object_ids << object.id if write_object(object, export: export, zip: zip, used_paths: used_paths)
      end
    end

    if object_ids.any? || export.skipped_pdf_paths.any?
      FileUtils.mv(tmp_path, part_path)
      export.update_columns(
        parts: export.parts.merge(
          offset.to_s => {
            "object_ids" => object_ids.uniq,
            "file_paths" => used_paths.to_a.drop(seed_count),
            "skipped_pdf_paths" => export.skipped_pdf_paths,
            "fs_api_outages" => @fs_api_outages.to_i
          }
        ),
        updated_at: Time.current
      )
    else
      FileUtils.rm_f(tmp_path)
    end
  end

  def finalize_export(export)
    unless export.finalized_at?
      final_tmp_path = "#{export.storage_path}.tmp"
      FileUtils.mkdir_p(File.dirname(export.storage_path))

      ::Zip::OutputStream.open(final_tmp_path) do |zip|
        export.parts.keys.map(&:to_i).sort.each do |offset|
          ::Zip::File.open(part_path(export, offset)) do |part_zip|
            part_zip.each { |entry| zip.copy_raw_entry(entry) }
          end
        end

        prepare_summary(export: export, zip: zip) if export.settings['summary']
      end

      FileUtils.mv(final_tmp_path, export.storage_path)
      skipped_pdf_paths = export.parts.keys.map(&:to_i).sort.flat_map { |offset| export.parts.dig(offset.to_s, "skipped_pdf_paths") || [] }
      export.update_columns(finalized_at: Time.current, skipped_pdf_paths: skipped_pdf_paths, updated_at: Time.current)
    end

    publish_download_events(export)
    cleanup_parts(export)

    Notifications::ExportFinished.find_or_create_by!(user: export.user, export: export)
  end

  def publish_download_events(export)
    remaining = export.parts.dup

    remaining.keys.map(&:to_i).sort.each do |offset|
      key = offset.to_s
      object_ids = remaining.dig(key, "object_ids") || []

      MessageObject.where(id: object_ids).find_each do |object|
        EventBus.publish(:message_object_downloaded, object)
      end

      remaining.delete(key)
      export.update_columns(parts: remaining, updated_at: Time.current)
    end
  end
end
