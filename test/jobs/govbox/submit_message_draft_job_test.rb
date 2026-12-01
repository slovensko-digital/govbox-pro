require "test_helper"

class Govbox::SubmitMessageDraftJobTest < ActiveJob::TestCase
  test "a bulk submission waits for an in-flight submission before calling GovBox" do
    individual, bulk = messages(:ssd_main_general_draft_two, :ssd_main_draft)
    submitted_ids = []
    post = lambda do |_url, body, _headers|
      message_id = JSON.parse(body).fetch("message_id")
      submitted_ids << message_id
      # Let another worker try the bulk job before the individual request returns.
      GoodJob.perform_inline("default", limit: 1) if message_id == individual.uuid
      Faraday::Response.new(status: 200, body: '{"receive_result":0,"save_to_outbox_result":0}')
    end

    Govbox::SubmitMessageDraftJob.stub :queue_adapter, GoodJob::Adapter.new(execution_mode: :external) do
      Govbox::SubmitMessageDraftJob.set(job_context: :asap).perform_later(individual)
      assert_not Govbox::SubmitMessageDraftJob.perform_later(individual)
      GoodJob::Batch.enqueue { Govbox::SubmitMessageDraftJob.perform_later(bulk, bulk_submit: true) }

      Faraday.stub :post, post do
        GoodJob.perform_inline("asap", limit: 1)
        assert_equal [individual.uuid], submitted_ids

        GoodJob.perform_inline("default", limit: 1)
        assert_equal [individual.uuid, bulk.uuid], submitted_ids
      end
    end
  end

  test "should create MessageSubmissionRequest and publish message_draft_submitted event" do
    message_draft = messages(:ssd_main_general_draft_two)
    box = message_draft.thread.box

    message_submission_requests_count = box.message_submission_requests.count

    sktalk_api_mock = Minitest::Mock.new
    sktalk_api_mock.expect :receive_and_save_to_outbox, [true, 200, {"receive_result": 0 , "save_to_outbox_result": 0}], [Hash]
    sktalk_api_mock.expect :receive_and_save_to_outbox_url, 'https://request_url.com'

    ::Upvs::GovboxApi::SkTalk.stub :new, sktalk_api_mock do
      assert_enqueued_with(job: Automation::ApplyRulesForEventJob, args: [:message_draft_submitted, message_draft]) do
        Govbox::SubmitMessageDraftJob.new.perform(message_draft)
      end
    end

    assert_mock sktalk_api_mock
    assert_equal message_submission_requests_count + 1, box.message_submission_requests.reload.count
    assert_equal 'https://request_url.com', box.message_submission_requests.last.request_url
    assert_equal 200, box.message_submission_requests.last.response_status
  end
end
