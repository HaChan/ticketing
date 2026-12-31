require "test_helper"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  setup { @user = create(:user, email: "buyer@example.com") }

  test "logs in and returns a token" do
    assert_difference -> { @user.sessions.count } => 1 do
      post_session({ email: " Buyer@Example.COM ", password: "a" * 12 }, headers: { "User-Agent" => "TestAgent/1.0" })
    end

    assert_response 201
    body = response.parsed_body
    assert_equal %w[token], body.keys
    assert_kind_of String, body["token"]
    assert_predicate body["token"], :present?
    session = @user.sessions.sole
    assert_equal Digest::SHA256.hexdigest(body["token"]), session.token_digest
    assert_not_equal body["token"], session.token_digest
    assert_equal "127.0.0.1", session.ip_address
    assert_equal "TestAgent/1.0", session.user_agent
  end

  test "wrong password and unknown email get the same 401" do
    assert_no_difference -> { ::Session.count } do
      [
        { email: "buyer@example.com", password: "b" * 12 },
        { email: "nobody@example.com", password: "a" * 12 },
      ].each do |params|
        post_session params

        assert_response 401
        assert_equal({ "error" => "invalid_credentials" }, response.parsed_body)
      end
    end
  end

  test "missing, blank or non-string credentials get 401" do
    assert_no_difference -> { ::Session.count } do
      [
        {},
        { email: "buyer@example.com" },
        { email: "buyer@example.com", password: "" },
        { email: "buyer@example.com", password: 123 },
        { email: ["buyer@example.com"], password: { x: 1 } },
      ].each do |params|
        post_session params

        assert_response 401, params.inspect
        assert_equal({ "error" => "invalid_credentials" }, response.parsed_body, params.inspect)
      end
    end
  end

  test "logout revokes only the current token" do
    a = create(:session, user: @user)
    b = create(:session, user: @user)

    assert_difference -> { ::Session.count } => -1 do
      assert_no_queries_match(/\bUPDATE\b/i) { delete_session a.token }
    end

    assert_response 204
    assert_empty response.body
    assert_not ::Session.exists?(a.id)
    assert ::Session.exists?(b.id)

    delete_session a.token

    assert_response 401
    assert_equal({ "error" => "unauthorized" }, response.parsed_body)

    delete_session b.token

    assert_response 204
  end

  test "missing, malformed or unknown token gets 401" do
    s = create(:session, user: @user)

    assert_no_difference -> { ::Session.count } do
      [
        nil,
        "Bearer ",
        "Bearer nope",
        ActionController::HttpAuthentication::Basic.encode_credentials("buyer@example.com", "a" * 12),
        "Bearer #{s.token_digest}",
      ].each do |authorization|
        delete_session headers: { "Authorization" => authorization }.compact

        assert_response 401, authorization.inspect
        assert_equal({ "error" => "unauthorized" }, response.parsed_body, authorization.inspect)
      end
    end
  end

  test "a session works for 30 days after creation, then gets 401" do
    a = create(:session, user: @user)
    b = create(:session, user: @user)
    stamp = b.reload.updated_at

    travel 30.days - 1.minute
    delete_session a.token

    assert_response 204

    travel 2.minutes
    delete_session b.token

    assert_response 401
    assert_equal({ "error" => "unauthorized" }, response.parsed_body)
    assert ::Session.exists?(b.id)
    assert_equal stamp, b.reload.updated_at
  end

  test "login allows 10 requests per IP, failed ones included, then 429" do
    9.times do
      post_session({ email: "buyer@example.com", password: "b" * 12 })

      assert_response 401
    end
    post_session({ email: "buyer@example.com", password: "a" * 12 })

    assert_response 201

    assert_no_difference -> { ::Session.count } do
      post_session({ email: "buyer@example.com", password: "a" * 12 })

      assert_response 429
    end

    assert_equal({ "error" => "rate_limited" }, response.parsed_body)
  end

  test "login limit is per IP, resets after 3 minutes, and does not cover logout" do
    token = create(:session, user: @user).token
    wrong = { email: "buyer@example.com", password: "b" * 12 }

    freeze_time
    11.times { post_session wrong }

    assert_response 429

    post_session wrong, env: { "REMOTE_ADDR" => "203.0.113.9" }

    assert_response 401

    delete_session token

    assert_response 204

    travel 179.seconds
    post_session wrong

    assert_response 429

    travel 2.seconds
    post_session wrong

    assert_response 401
  end

  private

  def post_session(params, headers: {}, env: {})
    post "/session", params:, headers:, env:, as: :json
  end

  def delete_session(token = nil, headers: {})
    headers = { "Authorization" => "Bearer #{token}" } if token
    delete "/session", headers:
  end
end
