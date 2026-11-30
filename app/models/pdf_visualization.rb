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

  def current?
    content_digest == owner.content_digest
  end

  def downloadable?
    ready? && current?
  end

  def preparing?
    pending? && current? && updated_at > 1.hour.ago
  end

  # Preparing it again would not give a different answer.
  def settled?
    downloadable? || preparing? || (too_large? && current?)
  end
end
