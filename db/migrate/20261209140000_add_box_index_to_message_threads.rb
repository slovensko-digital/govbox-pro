# frozen_string_literal: true

class AddBoxIndexToMessageThreads < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :message_threads, :box_id, algorithm: :concurrently
  end
end
