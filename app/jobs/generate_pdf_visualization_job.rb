class GeneratePdfVisualizationJob < ApplicationJob
  retry_on StandardError, attempts: 1 do |job, error|
    Rollbar.error(error)
    job.arguments.first.failed!
  end

  discard_on ActiveJob::DeserializationError

  retry_on Fs::Api::PdfVisualizationUnavailable, wait: :polynomially_longer, attempts: 3 do |job, _error|
    job.arguments.first.failed!
  end

  # Waits for a free slot of the FS API in the queue, not in a worker thread.
  rescue_from Fs::Api::PdfVisualizationBusy do |error|
    busy_answers = exception_executions[error.class.name] = exception_executions.fetch(error.class.name, 0) + 1

    if busy_answers < Fs::Api::PDF_VISUALIZATION_ATTEMPTS
      retry_job(wait: error.retry_after, error: error)
    else
      arguments.first.failed!
    end
  end

  def perform(pdf_visualization)
    requested_for = pdf_visualization.content_digest
    pdf = pdf_visualization.owner.prepare_pdf_visualization_from_form(in_background: true)
    return if pdf_visualization.reload.content_digest != requested_for # prepared again for newer content meanwhile

    pdf_visualization.update!(status: pdf ? :ready : :failed, content: pdf)
  rescue Fs::Api::PdfVisualizationTooLarge
    pdf_visualization.too_large!
  end
end
