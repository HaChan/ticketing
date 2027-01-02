require "test_helper"

class AssistantsControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @user = create(:user)
    @token = create(:session, user: @user).token
  end

  test "a question returns 202 and enqueues the job for the current user" do
    organizer = create(:user, :organizer)
    long = "a" * 500

    [
      [@user, @token, "  Where is my order?  ", "Where is my order?"],
      [organizer, create(:session, user: organizer).token, "  Where is my order?  ", "Where is my order?"],
      [@user, @token, long, long],
    ].each do |user, token, question, saved|
      post_question({ question: }, token:)

      assert_response 202
      ai_request = AiRequest.last
      assert_equal({ "id" => ai_request.id, "status" => "pending" }, response.parsed_body)
      assert_equal ["order_question", user.id, nil, { "question" => saved }],
        [ai_request.kind, ai_request.user_id, ai_request.event_id, ai_request.input]
      assert_enqueued_with(job: AnswerOrderQuestionJob, args: [{ ai_request_id: ai_request.id }])
    end
  end

  test "a missing, blank, non-string or too long question is 400 invalid_question" do
    [nil, "", "   ", "a" * 501, 123, ["a"], { a: 1 }].each do |question|
      ApplicationController.cache_store.clear

      post_question(question.nil? ? {} : { question: })

      assert_response 400, question.inspect
      assert_equal({ "error" => "invalid_question" }, response.parsed_body, question.inspect)
    end

    assert_equal 0, AiRequest.count
    assert_no_enqueued_jobs
  end

  test "a question containing NUL is 400 invalid_question" do
    post_question({ question: "a\u0000b" })

    assert_response 400
    assert_equal({ "error" => "invalid_question" }, response.parsed_body)
    assert_equal 0, AiRequest.count
    assert_no_enqueued_jobs
  end

  test "no token is 401" do
    post_question({ question: "Where is my order?" }, token: nil)

    assert_response 401
    assert_equal({ "error" => "unauthorized" }, response.parsed_body)
  end

  test "the 6th question in a minute gets 429, per user" do
    other = create(:session).token

    5.times do
      post_question({ question: "Where is my order?" })

      assert_response 202
    end

    post_question({ question: "Where is my order?" })

    assert_response 429
    assert_equal({ "error" => "rate_limited" }, response.parsed_body)

    post_question({ question: "Where is my order?" }, token: other)

    assert_response 202

    travel 61.seconds
    post_question({ question: "Where is my order?" })

    assert_response 202
  end

  private

  def post_question(params, token: @token)
    headers = token ? { "Authorization" => "Bearer #{token}" } : {}
    post("/assistant", params:, headers:, as: :json)
  end
end
