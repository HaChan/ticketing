require "test_helper"

class SignupsControllerTest < ActionDispatch::IntegrationTest
  test "creates a user and returns a token" do
    assert_difference -> { User.count } => 1 do
      post_signup email: "Buyer@Example.com "
    end

    assert_response 201
    body = response.parsed_body
    assert_equal %w[token user], body.keys.sort
    assert_kind_of String, body["token"]
    assert_predicate body["token"], :present?
    assert_equal({ "id" => User.last.id, "email" => "buyer@example.com", "role" => "buyer", "time_zone" => "UTC" },
      body["user"])
    assert User.last.authenticate("a" * 12)
  end

  test "stores only the token digest, with ip and user agent" do
    post_signup headers: { "User-Agent" => "TestAgent/1.0" }

    token = response.parsed_body["token"]
    session = User.last.sessions.sole
    assert_equal Digest::SHA256.hexdigest(token), session.token_digest
    assert_not_equal token, session.token_digest
    assert_equal "127.0.0.1", session.ip_address
    assert_equal "TestAgent/1.0", session.user_agent
  end

  test "password under 12 characters" do
    assert_no_difference -> { User.count } do
      post_signup password: "a" * 11
    end

    assert_response 422
    assert_equal({ "error" => "invalid_password" }, response.parsed_body)
  end

  test "taken email, in any case" do
    User.create!(email: "taken@example.com", password: "a" * 12, role: "buyer")

    assert_no_difference -> { User.count } do
      post_signup email: "Taken@Example.COM"
    end

    assert_response 422
    assert_equal({ "error" => "email_taken" }, response.parsed_body)
  end

  test "invalid role" do
    assert_no_difference -> { User.count } do
      post_signup role: "admin"
    end

    assert_response 422
    assert_equal({ "error" => "invalid_role" }, response.parsed_body)
  end

  test "malformed email" do
    assert_no_difference -> { User.count } do
      post_signup email: "not-an-email"
    end

    assert_response 422
    assert_equal({ "error" => "invalid_email" }, response.parsed_body)
  end

  test "ignores attributes other than email, password and role" do
    post_signup time_zone: "Asia/Tokyo", password_digest: "x"

    assert_response 201
    assert_equal "UTC", User.last.time_zone
    assert User.last.authenticate("a" * 12)
  end

  test "signup allows 10 requests per IP, failed ones included, then 429" do
    5.times do
      post_signup password: "a" * 11

      assert_response 422
    end
    5.times do |i|
      post_signup email: "buyer#{i}@example.com"

      assert_response 201
    end

    assert_no_difference -> { User.count } do
      post_signup email: "late@example.com"

      assert_response 429
    end

    assert_equal({ "error" => "rate_limited" }, response.parsed_body)
  end

  private

  def post_signup(headers: {}, **overrides)
    post "/signup",
      params: { email: "buyer@example.com", password: "a" * 12, role: "buyer" }.merge(overrides),
      headers:, as: :json
  end
end
