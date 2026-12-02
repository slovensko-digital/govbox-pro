class PdfStatusComponent < ViewComponent::Base
  def initialize(message_object:)
    @message_object = message_object
    @message = message_object.message
    @pdf_visualization = message_object.fs_pdf_source&.pdf_visualization
  end
end
