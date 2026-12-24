class DeleteExpiredExportsJob < ApplicationJob
  # Goes through the files, not the records, because the exports of a deleted user have no records anymore
  def perform(directory = Rails.root.join("storage", "exports").to_s)
    Dir.glob(File.join(directory, "*", "govbox-pro-export-*.zip")).each do |path|
      File.delete(path) if File.mtime(path) < Export::RETENTION.ago.beginning_of_day
    end
  end
end
