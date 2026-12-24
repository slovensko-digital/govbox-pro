require "test_helper"

class DeleteExpiredExportsJobTest < ActiveJob::TestCase
  setup { @directory = Dir.mktmpdir }

  teardown { FileUtils.remove_entry(@directory) }

  test "deletes export files after the last day they are available" do
    travel_to Time.zone.local(2026, 3, 31, 4, 30) do
      expired = export_file("1/govbox-pro-export-#1-2026-03-23.zip", finished_at: Time.zone.local(2026, 3, 23, 23, 59))
      available = export_file("1/govbox-pro-export-#2-2026-03-24.zip", finished_at: Time.zone.local(2026, 3, 24, 0, 1))

      DeleteExpiredExportsJob.perform_now(@directory)

      assert_not File.exist?(expired)
      assert File.exist?(available)
    end
  end

  test "keeps an export file as long as the export says it is available" do
    export = Export.create!(user: users(:accountants_basic), finalized_at: Time.zone.local(2026, 3, 1, 0, 1))
    path = export_file(export.file_name, finished_at: export.finalized_at)

    travel_to export.available_until.in_time_zone.end_of_day do
      DeleteExpiredExportsJob.perform_now(@directory)

      assert_not export.expired?
      assert File.exist?(path)
    end

    travel_to export.available_until.in_time_zone.end_of_day + 1.second do
      DeleteExpiredExportsJob.perform_now(@directory)

      assert export.expired?
      assert_not File.exist?(path)
    end
  end

  test "deletes only finished exports" do
    part = export_file("tmp/export-1/part-0.zip", finished_at: 1.year.ago)
    other = export_file("1/other.zip", finished_at: 1.year.ago)

    DeleteExpiredExportsJob.perform_now(@directory)

    assert File.exist?(part)
    assert File.exist?(other)
  end

  private

  def export_file(name, finished_at:)
    path = File.join(@directory, name)
    FileUtils.mkdir_p(File.dirname(path))
    FileUtils.touch(path, mtime: finished_at.to_time)
    path
  end
end
