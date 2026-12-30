require "test_helper"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  setup { @user = User.create!(email: "buyer@example.com", password: "a" * 12, role: "buyer") }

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
        { email: "nobody@example.com", password: "a" * 12 }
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
        { email: [ "buyer@example.com" ], password: { x: 1 } }
      ].each do |params|
        post_session params

        assert_response 401, params.inspect
        assert_equal({ "error" => "invalid_credentials" }, response.parsed_body, params.inspect)
      end
    end
  end

  private

  def post_session(params, headers: {})
    post "/session", params:, headers:, as: :json
  end
end
