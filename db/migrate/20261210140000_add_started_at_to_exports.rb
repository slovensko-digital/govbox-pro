# frozen_string_literal: true

class AddStartedAtToExports < ActiveRecord::Migration[8.1]
  def up
    add_column :exports, :started_at, :datetime

    # Exports started before this column existed are not started again
    execute <<~SQL.squish
      UPDATE exports
      SET started_at = started.created_at
      FROM (
        SELECT export_id, MAX(created_at) AS created_at
        FROM notifications
        WHERE type = 'Notifications::ExportStarted' AND export_id IS NOT NULL
        GROUP BY export_id
      ) started
      WHERE started.export_id = exports.id
    SQL
  end

  def down
    remove_column :exports, :started_at
  end
end
