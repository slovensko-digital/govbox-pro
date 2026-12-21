# frozen_string_literal: true

require "test_helper"

class PdfStatusComponentTest < ViewComponent::TestCase
  setup do
    @form = message_objects(:fs_accountants_draft_uzmujv14_form2)
    @form.message.form.update!(pdf_supported: true)
    @form.tenant.enable_feature(:fs_pdf_visualization, force: true)
    @message = @form.message
  end

  test "nothing asked for yet renders only an empty place for the strip" do
    render_inline(PdfStatusComponent.new(message_object: @form))

    assert_selector "div#pdf_status_message_object_#{@form.id}"
    assert_no_text "PDF"
  end

  test "a prepared PDF costs one digest of the form for both places the page shows it" do
    @form.prepare_pdf!.update!(status: :ready, content: "%PDF")
    form = MessageObject.find(@form.id)
    digests = 0
    hexdigest = Digest::SHA256.method(:hexdigest)

    Digest::SHA256.stub(:hexdigest, ->(value) { digests += 1; hexdigest.call(value) }) do
      render_inline(PdfStatusComponent.new(message_object: form))
      render_inline(PdfMenuItemComponent.new(message_object: form))
    end

    assert_equal 1, digests
    assert_link "Stiahnuť ako PDF"
  end

  test "a PDF being prepared says so and that the user can keep working" do
    @form.prepare_pdf!

    render_inline(PdfStatusComponent.new(message_object: @form))

    assert_text "Pripravujeme PDF formulára. Zvyčajne to trvá pár sekúnd, medzitým môžete pokračovať v práci."
    assert_no_link "Stiahnuť PDF"
  end

  test "a prepared PDF offers its download" do
    @form.prepare_pdf!.update!(status: :ready, content: "%PDF")

    render_inline(PdfStatusComponent.new(message_object: @form))

    assert_text "PDF je pripravené."
    assert_link "Stiahnuť PDF", href: "/messages/#{@message.id}/message_objects/#{@form.id}/download_pdf"
  end

  test "a PDF that failed offers to try again" do
    @form.prepare_pdf!.failed!

    render_inline(PdfStatusComponent.new(message_object: @form))

    assert_text "PDF sa nepodarilo pripraviť."
    assert_selector "form[action='/messages/#{@message.id}/message_objects/#{@form.id}/prepare_pdf'][method='post'] button", text: "Skúsiť znova"
  end

  test "a form too large for a PDF offers its original" do
    @form.prepare_pdf!.too_large!

    render_inline(PdfStatusComponent.new(message_object: @form))

    assert_text "Formulár je na PDF príliš veľký."
    assert_link "Stiahnuť originál", href: "/messages/#{@message.id}/message_objects/#{@form.id}/download"
  end

  test "a PDF made for content the form no longer has is not shown" do
    @form.prepare_pdf!.update!(status: :ready, content: "%PDF")
    @form.message_object_datum.update_column(:blob, "<changed/>")

    render_inline(PdfStatusComponent.new(message_object: @form.reload))

    assert_no_text "PDF"
  end

  test "a PDF still pending long after its job must have died is not shown as being prepared" do
    @form.prepare_pdf!.update_columns(updated_at: (PdfVisualization::PREPARING_AT_MOST + 1.minute).ago)

    render_inline(PdfStatusComponent.new(message_object: @form.reload))

    assert_no_text "Pripravujeme"
  end

  test "the message view shows the strip under its header" do
    @form.prepare_pdf!.update!(status: :ready, content: "%PDF")

    render_inline(MessageComponent.new(message: @message, mode: :thread_view))

    assert_selector "div#pdf_status_message_object_#{@form.id}", text: "PDF je pripravené."
  end
end
