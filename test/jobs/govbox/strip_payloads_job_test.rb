require "test_helper"

class Govbox::StripPayloadsJobTest < ActiveJob::TestCase
  setup do
    raw_payloads = Govbox::Message.pluck(:id, :payload).to_h
    govbox_messages(:ssd_outbox, :ssd_referring_to_outbox_message).each { |govbox_message| Govbox::ProcessMessageJob.new.perform(govbox_message) }
    raw_payloads.each { |id, payload| Govbox::Message.find(id).update_columns(payload: payload) }
  end

  test "strips processed payloads batch by batch" do
    first_id, *other_ids = Govbox::Message.processed.order(:id).pluck(:id)
    assert other_ids.any?

    Govbox::StripPayloadsJob.new.perform(0, batch_bytes: 1)

    assert stripped?(first_id)
    assert other_ids.none? { |id| stripped?(id) }
    assert_enqueued_with(job: Govbox::StripPayloadsJob, args: [first_id, { batch_bytes: 1, pause: 3.minutes }])

    (other_ids.size + 1).times { perform_enqueued_jobs(only: Govbox::StripPayloadsJob) }

    assert other_ids.all? { |id| stripped?(id) }
    assert_no_enqueued_jobs only: Govbox::StripPayloadsJob
  end

  test "skips messages that were not processed" do
    Govbox::StripPayloadsJob.new.perform
    perform_enqueued_jobs(only: Govbox::StripPayloadsJob)

    assert_equal "MyContent", govbox_messages(:one).reload.payload["objects"].first["content"]
  end

  test "never parses payload in SQL" do
    statements = []
    callback = ->(*, payload) { statements << payload[:sql] }

    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
      Govbox::StripPayloadsJob.new.perform
    end

    assert statements.any? { |sql| sql.include?("pg_column_size") }
    assert_empty statements.grep(/payload\s*(->|#>|::)/)
  end

  test "waits while WAL archiving is behind" do
    job = Govbox::StripPayloadsJob.new

    job.stub :wal_archive_backlog, 10.gigabytes do
      job.perform(0)
    end

    assert Govbox::Message.processed.pluck(:id).none? { |id| stripped?(id) }
    assert_enqueued_with(job: Govbox::StripPayloadsJob, args: [0, { batch_bytes: 500.megabytes, pause: 3.minutes }])
  end

  test "reads no WAL archive backlog when archiving is off" do
    assert_nil Govbox::StripPayloadsJob.new.send(:wal_archive_backlog)
  end

  test "counts the WAL segments written since the last archived one" do
    archiver = ["on", "000000010000000300000002", "0000000100000002000000FF", 16.megabytes]

    ActiveRecord::Base.connection.stub :select_rows, [archiver] do
      assert_equal 3 * 16.megabytes, Govbox::StripPayloadsJob.new.send(:wal_archive_backlog)
    end
  end

  test "waits when archiving is on but nothing is recorded as archived, e.g. after a crash reset the statistics" do
    job = Govbox::StripPayloadsJob.new

    ActiveRecord::Base.connection.stub :select_rows, [["on", "000000010000000300000002", nil, 16.megabytes]] do
      job.perform(0)
    end

    assert(Govbox::Message.processed.pluck(:id).none? { |id| stripped?(id) })
    assert_enqueued_with(job: Govbox::StripPayloadsJob, args: [0, { batch_bytes: 500.megabytes, pause: 3.minutes }])
  end

  test "logs the id of a payload it fails to strip" do
    first_id = Govbox::Message.processed.order(:id).pick(:id)
    failing = Govbox::Message.find(first_id)
    failing.define_singleton_method(:strip_content!) { raise "strip failed" }
    logged = []

    Govbox::Message.stub :find, failing do
      Rails.logger.stub :error, ->(message) { logged << message } do
        assert_raises(RuntimeError) { Govbox::StripPayloadsJob.new.perform }
      end
    end

    assert logged.any? { |message| message.include?("id #{first_id}") }
  end

  test "counts an interrupted batch as an attempt" do
    assert_includes Govbox::StripPayloadsJob.ancestors, GoodJob::ActiveJobExtensions::InterruptErrors
  end

  private

  def stripped?(id)
    Govbox::Message.find(id).payload["objects"].none? { |object| object.key?("content") }
  end
end
