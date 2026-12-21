class GeneratePdfVisualizationJob < ApplicationJob
  rescue_from StandardError do |error|
    Rollbar.error(error)
    finish(:failed)
  end

  discard_on ActiveJob::DeserializationError

  retry_on Fs::Api::PdfVisualizationUnavailable, wait: :polynomially_longer, attempts: 3 do |job, _error|
    job.finish(:failed)
  end

  rescue_from Fs::Api::PdfVisualizationBusy do |error|
    if executions_for([Fs::Api::PdfVisualizationBusy]) < Fs::Api::PDF_VISUALIZATION_ATTEMPTS
      retry_job(wait: error.retry_after, error: error)
    else
      finish(:failed)
    end
  end

  def perform(pdf_visualization)
    @content_digest = pdf_visualization.content_digest
    pdf = pdf_visualization.owner.prepare_pdf_visualization_from_form(in_background: true)
    finish(pdf ? :ready : :failed, content: pdf)
  rescue Fs::Api::PdfVisualizationTooLarge
    finish(:too_large)
  end

  def finish(status, content: nil)
    pdf_visualization = arguments.first
    pdf_visualization.with_lock do
      pdf_visualization.update!(status: status, content: content) if pdf_visualization.content_digest == @content_digest
    end
  end
end
