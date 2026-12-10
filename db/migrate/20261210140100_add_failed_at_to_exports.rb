# frozen_string_literal: true

class AddFailedAtToExports < ActiveRecord::Migration[8.1]
  def change
    add_column :exports, :failed_at, :datetime
  end
end
