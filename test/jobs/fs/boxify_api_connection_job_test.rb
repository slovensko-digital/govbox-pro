require "test_helper"

class Fs::BoxifyApiConnectionJobTest < ActiveJob::TestCase
  setup do
    clear_enqueued_jobs
  end

  test "marks authentication failure and does not retry when FS rejects credentials" do
    api_connection = api_connections(:fs_api_connection1)

    FsEnvironment.fs_client.stub :api, fs_api_raising(Fs::AuthenticationError.new("bad credentials")) do
      Fs::BoxifyApiConnectionJob.perform_now(api_connection)
    end

    assert api_connection.reload.authentication_failed?
    assert_no_enqueued_jobs only: Fs::BoxifyApiConnectionJob
  end

  test "retries other errors at most three times" do
    api_connection = api_connections(:fs_api_connection1)

    FsEnvironment.fs_client.stub :api, fs_api_raising(StandardError.new("temporary outage")) do
      Fs::BoxifyApiConnectionJob.perform_later(api_connection)

      2.times do
        perform_enqueued_jobs only: Fs::BoxifyApiConnectionJob
        assert_enqueued_jobs 1, only: Fs::BoxifyApiConnectionJob
      end

      error = assert_raises(StandardError) { perform_enqueued_jobs only: Fs::BoxifyApiConnectionJob }
      assert_equal "temporary outage", error.message
    end

    assert_no_enqueued_jobs only: Fs::BoxifyApiConnectionJob
    assert_not api_connection.reload.authentication_failed?
  end

  test "retries a temporary FS error every 30 minutes for 8 hours" do
    api_connection = api_connections(:fs_api_connection1)

    FsEnvironment.fs_client.stub :api, fs_api_raising(Fs::TemporaryError.new("Temporary PFS error")) do
      Fs::BoxifyApiConnectionJob.perform_later(api_connection)

      16.times do
        perform_enqueued_jobs only: Fs::BoxifyApiConnectionJob
        assert_enqueued_jobs 1, only: Fs::BoxifyApiConnectionJob
        assert_in_delta 32.minutes.from_now.to_f, enqueued_jobs.last[:at], 3.minutes.to_i
      end

      assert_raises(Fs::TemporaryError) { perform_enqueued_jobs only: Fs::BoxifyApiConnectionJob }
    end

    assert_no_enqueued_jobs only: Fs::BoxifyApiConnectionJob
  end

  private

  def fs_api_raising(error)
    Object.new.tap do |fs_api|
      fs_api.define_singleton_method(:get_subjects) { raise error }
    end
  end
end
