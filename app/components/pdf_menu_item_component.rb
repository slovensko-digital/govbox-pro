class PdfMenuItemComponent < ViewComponent::Base
  def initialize(message_object:)
    @message_object = message_object
    @message = message_object.message
    @fs_pdf_source = message_object.fs_pdf_source
    @pdf_visualization = @fs_pdf_source&.pdf_visualization
  end
end
