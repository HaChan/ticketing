require "test_helper"

class MeControllerTest < ActionDispatch::IntegrationTest
  test "returns the token owner, the same object signup returns" do
    other = User.create!(email: "org@example.com", password: "a" * 12, role: "organizer")
    other_token = other.sessions.create!.token
    post "/signup", params: { email: "buyer@example.com", password: "a" * 12, role: "buyer" }, as: :json
    signup = response.parsed_body
    buyer = User.find_by!(email: "buyer@example.com")

    get_me signup["token"]

    assert_response 200
    assert_equal({ "id" => buyer.id, "email" => "buyer@example.com", "role" => "buyer", "time_zone" => "UTC" }, response.parsed_body)
    assert_equal signup["user"], response.parsed_body

    get_me other_token

    assert_response 200
    assert_equal({ "id" => other.id, "email" => "org@example.com", "role" => "organizer", "time_zone" => "UTC" }, response.parsed_body)
  end

  test "missing, unknown, expired or revoked token gets 401" do
    user = User.create!(email: "buyer@example.com", password: "a" * 12, role: "buyer")
    revoked = user.sessions.create!.token
    expired = user.sessions.create!.token

    delete "/session", headers: { "Authorization" => "Bearer #{revoked}" }

    assert_response 204

    [ nil, "nope", revoked ].each do |token|
      get_me token

      assert_response 401, token.inspect
      assert_equal({ "error" => "unauthorized" }, response.parsed_body, token.inspect)
    end

    travel 30.days + 1.minute
    get_me expired

    assert_response 401
    assert_equal({ "error" => "unauthorized" }, response.parsed_body)
  end

  private

  def get_me(token = nil)
    get "/me", headers: token ? { "Authorization" => "Bearer #{token}" } : {}
  end
end
