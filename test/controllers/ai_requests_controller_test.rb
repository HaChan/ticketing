require "test_helper"

class AiRequestsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @event = create(:event)
  end

  test "polling shows a pending, a done and a failed request" do
    output = { "summary" => "s", "best_day" => "2026-12-26", "total_cents" => 1500 }

    [
      [create(:ai_request, event: @event), "pending", nil, nil],
      [create(:ai_request, :done, event: @event), "done", output, nil],
      [create(:ai_request, :failed, event: @event), "failed", nil, "invalid_output"],
    ].each do |ai_request, status, expected_output, error|
      get_request ai_request.id

      assert_response 200, status
      assert_equal({ "id" => ai_request.id, "status" => status, "output" => expected_output, "error" => error },
        response.parsed_body, status,)
    end
  end

  test "another user's or an unknown request is 404, and no token is 401" do
    ai_request = create(:ai_request, event: @event)

    get_request ai_request.id

    assert_response 200

    [[ai_request.id, create(:user, :organizer)], [0, @event.organizer]].each do |id, user|
      get_request id, token: create(:session, user:).token

      assert_response 404, id.to_s
      assert_empty response.body, id.to_s
    end

    get_request ai_request.id, token: nil

    assert_response 401
    assert_equal({ "error" => "unauthorized" }, response.parsed_body)
  end

  private

  def get_request(id, token: create(:session, user: @event.organizer).token)
    headers = token ? { "Authorization" => "Bearer #{token}" } : {}
    get "/ai_requests/#{id}", headers:
  end
end
