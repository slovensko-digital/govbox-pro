module ExportPreviewHelper
  # Previewed paths of every exported message object, keyed by the object.
  def preview_filepaths(export, message_threads:)
    ExportJob.new.preview(export, message_threads: message_threads)
             .flat_map { |_thread, messages| messages.flat_map(&:last) }
             .to_h
  end
end
