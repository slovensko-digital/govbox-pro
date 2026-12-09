require "test_helper"

class Fs::DownloadSentMessageRelatedMessagesJobTest < ActiveJob::TestCase
  test "raises error if no related messages for outbox_message older than a day" do
    outbox_message = messages(:fs_accountants_outbox)
    outbox_message.update_column(:delivered_at, 2.days.ago)

    fs_api = Minitest::Mock.new
    fs_api.expect :obo_without_delegate, "obo_without_delegate"
    fs_api.expect :fetch_received_messages, {
      "count" => 0,
      "messages" => []
    },
    **{sent_message_id: outbox_message.metadata['fs_message_id'], page: 1, count: 25, from: nil, to: nil}

    fs_api.expect :fetch_received_messages, {
      "count" => 0,
      "messages" => []
    },
    **{sent_message_id: outbox_message.metadata['fs_message_id'], page: 1, count: 25, from: nil, to: nil, obo: "obo_without_delegate"}

    FsEnvironment.fs_client.stub :api, fs_api do
      assert_raise(Fs::DownloadSentMessageRelatedMessagesJob::MissingRelatedMessagesError) do
        Fs::DownloadSentMessageRelatedMessagesJob.new.perform(outbox_message)
      end
    end
  end

  test "keeps checking for related messages every few minutes, at most every hour, until outbox_message is a day old" do
    travel_to Time.zone.parse("2026-12-09 10:00")
    outbox_message = messages(:fs_accountants_outbox)
    outbox_message.update_column(:delivered_at, Time.current)
    waits = []

    fs_api = Class.new do
      def obo_without_delegate
        "obo_without_delegate"
      end

      def fetch_received_messages(**)
        { "count" => 0, "messages" => [] }
      end
    end.new

    FsEnvironment.fs_client.stub :api, fs_api do
      Fs::DownloadSentMessageRelatedMessagesJob.perform_later(outbox_message)
      perform_enqueued_jobs(only: Fs::DownloadSentMessageRelatedMessagesJob)

      while enqueued_jobs.any?
        retry_at = Time.zone.at(enqueued_jobs.last[:at])
        waits << (retry_at - Time.current).round
        travel_to retry_at
        perform_enqueued_jobs(only: Fs::DownloadSentMessageRelatedMessagesJob)
      end
    end

    assert_equal [5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55].map { |minutes| minutes * 60 }, waits.first(11)
    assert_equal [1.hour.to_i], waits.drop(11).uniq
    assert_in_delta 1.day, Time.current - outbox_message.delivered_at, 1.hour
  end

  test "does not raise error if related messages for outbox_message found with obo without delegate" do
    outbox_message = messages(:fs_accountants_outbox)

    fs_api = Minitest::Mock.new
    fs_api.expect :obo_without_delegate, "obo_without_delegate"
    fs_api.expect :fetch_received_messages, {
      "count" => 0,
      "messages" => []
    },
    **{sent_message_id: outbox_message.metadata['fs_message_id'], page: 1, count: 25, from: nil, to: nil}

    fs_api.expect :fetch_received_messages, {
      "count" => 1,
      "messages" => [
        {
          "message_id" => "12345"
        }
      ]
    },
    **{sent_message_id: outbox_message.metadata['fs_message_id'], page: 1, count: 25, from: nil, to: nil, obo: "obo_without_delegate"}

    FsEnvironment.fs_client.stub :api, fs_api do
      assert_enqueued_with(job: Fs::DownloadReceivedMessageJob) do
        Fs::DownloadSentMessageRelatedMessagesJob.new.perform(outbox_message)
      end
    end
  end

  test "fetches received message with API connection selected according to outbox message" do
    outbox_message = messages(:fs_accountants_multiple_api_connections_outbox)

    fs_api = Minitest::Mock.new

    fs_client = Minitest::Mock.new
    fs_client.expect :api, fs_api, **{api_connection: api_connections(:fs_api_connection5), box: outbox_message.box}

    fs_api.expect :obo_without_delegate, "obo_without_delegate"
    fs_api.expect :fetch_received_messages, {
      "count" => 1,
      "messages" => [
        {
          "message_id" => "12345"
        }
      ]
    },
    **{sent_message_id: outbox_message.metadata['fs_message_id'], page: 1, count: 25, from: nil, to: nil}

    assert_enqueued_with(job: Fs::DownloadReceivedMessageJob) do
      Fs::DownloadSentMessageRelatedMessagesJob.new.perform(outbox_message, fs_client: fs_client)
    end
  end
end
