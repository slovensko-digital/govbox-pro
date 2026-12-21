# == Schema Information
#
# Table name: pdf_visualizations
#
#  id             :bigint           not null, primary key
#  content        :binary
#  content_digest :string           not null
#  owner_type     :string           not null
#  status         :integer          not null
#  created_at     :datetime         not null
#  updated_at     :datetime         not null
#  owner_id       :bigint           not null
#
class PdfVisualization < ApplicationRecord
  belongs_to :owner, polymorphic: true

  enum :status, { pending: 0, ready: 1, failed: 2, too_large: 3 }

  # The job asks the FS API up to 10 times, each request up to 4 minutes, waiting in the queue between them.
  PREPARING_AT_MOST = 3.hours

  after_save_commit :broadcast_to_message

  def current?
    content_digest == owner.content_digest
  end

  def downloadable?
    ready? && current?
  end

  def preparing?
    pending? && current? && updated_at > PREPARING_AT_MOST.ago
  end

  # Preparing it again would not give a different answer.
  def settled?
    downloadable? || preparing? || (too_large? && current?)
  end

  private

  def broadcast_to_message
    form = owner.try(:message_object) || owner

    Turbo::StreamsChannel.broadcast_replace_to(
      form, :pdf,
      target: ActionView::RecordIdentifier.dom_id(form, :pdf_status),
      renderable: PdfStatusComponent.new(message_object: form),
      layout: false
    )
    Turbo::StreamsChannel.broadcast_replace_to(
      form, :pdf,
      target: ActionView::RecordIdentifier.dom_id(form, :pdf_menu_item),
      renderable: PdfMenuItemComponent.new(message_object: form),
      layout: false
    )
  end
end
