class GeneratePdfVisualizationJob < ApplicationJob
  discard_on ActiveJob::DeserializationError

  retry_on Fs::Api::PdfVisualizationUnavailable, wait: :polynomially_longer, attempts: 3 do |job, _error|
    job.arguments.first.failed!
  end

  def perform(pdf_visualization)
    pdf = pdf_visualization.owner.prepare_pdf_visualization_from_form(in_background: true)
    pdf_visualization.update!(status: pdf ? :ready : :failed, content: pdf)
  rescue Fs::Api::PdfVisualizationTooLarge
    pdf_visualization.too_large!
  end
end
