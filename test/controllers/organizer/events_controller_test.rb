require "test_helper"

module Organizer
  class EventsControllerTest < ActionDispatch::IntegrationTest
    test "organizer lists own events in every status with paid-only sales" do
      org = create(:user, :organizer)
      other = create(:user, :organizer)
      draft = create(:event, organizer: org, status: "draft", created_at: 4.days.ago)
      published = create(:event, organizer: org, status: "published", created_at: 3.days.ago)
      cancelled = create(:event, organizer: org, status: "cancelled", created_at: 2.days.ago)
      past = create(:event, organizer: org, status: "published", created_at: 1.day.ago)
      past.update_columns(starts_at: 1.day.ago)
      foreign = create(:event, organizer: other)
      { "paid" => [ 500, 700 ], "pending" => [ 1100 ], "refunded" => [ 1300 ] }.each do |status, amounts|
        amounts.each { |amount_cents| create(:order, event: published, status:, amount_cents:) }
      end
      create(:order, event: cancelled, status: "paid", amount_cents: 900)
      create(:order, event: foreign, status: "paid", amount_cents: 5000)

      list token: create(:session, user: org).token

      assert_response 200
      body = response.parsed_body
      assert_equal [
        { "id" => past.id, "status" => "published", "tickets_sold" => 0, "revenue_cents" => 0 },
        { "id" => cancelled.id, "status" => "cancelled", "tickets_sold" => 1, "revenue_cents" => 900 },
        { "id" => published.id, "status" => "published", "tickets_sold" => 2, "revenue_cents" => 1200 },
        { "id" => draft.id, "status" => "draft", "tickets_sold" => 0, "revenue_cents" => 0 }
      ], body["events"].map { _1.slice("id", "status", "tickets_sold", "revenue_cents") }
      assert_equal({
        "id" => published.id, "organizer_id" => org.id, "name" => "Concert", "description" => "Live show",
        "venue" => "Main hall", "starts_at" => published.reload.starts_at.utc.iso8601(6), "time_zone" => "UTC",
        "price_cents" => 1000, "capacity" => 10, "tickets_remaining" => 10, "status" => "published",
        "tickets_sold" => 2, "revenue_cents" => 1200
      }, body["events"].find { _1["id"] == published.id })
      assert_nil body["next_cursor"]
    end

    test "pages newest first by signed cursor, splitting ties on id" do
      org = create(:user, :organizer)
      token = create(:session, user: org).token
      e1 = create(:event, organizer: org, created_at: 3.days.ago)
      tied_at = 1.day.ago
      e2 = create(:event, organizer: org, created_at: tied_at)
      e3 = create(:event, organizer: org, created_at: tied_at)

      ids = []
      requests = 0
      cursor = nil
      loop do
        list token:, per: 1, **{ cursor: }.compact
        requests += 1

        assert_response 200
        assert_equal 1, response.parsed_body["events"].size
        ids << response.parsed_body["events"].first["id"]
        cursor = response.parsed_body["next_cursor"]
        break if cursor.nil? || requests > 3
      end

      assert_equal [ e3.id, e2.id, e1.id ], ids
      assert_equal 3, requests
    end

    test "invalid per or cursor gets 400" do
      org = create(:user, :organizer)
      other = create(:user, :organizer)
      token = create(:session, user: org).token
      create(:event, organizer: org)
      create_list(:event, 2, organizer: other)

      list token: create(:session, user: other).token, per: 1

      assert_response 200
      other_cursor = response.parsed_body["next_cursor"]
      assert other_cursor, "Expected a next_cursor for the other organizer"

      [
        [ { per: "0" }, "invalid_per_page" ],
        [ { per: "-1" }, "invalid_per_page" ],
        [ { per: "abc" }, "invalid_per_page" ],
        [ { cursor: "nope" }, "invalid_cursor" ],
        [ { cursor: other_cursor }, "invalid_cursor" ],
        [ { per: "0", cursor: "nope" }, "invalid_per_page" ]
      ].each do |params, error|
        list token:, **params

        assert_response 400, params.inspect
        assert_equal({ "error" => error }, response.parsed_body, params.inspect)
      end
    end

    test "missing, unknown or expired token gets 401" do
      expired = create(:session, user: create(:user, :organizer)).token

      [ nil, "nope" ].each do |token|
        list token: token

        assert_response 401, token.inspect
        assert_equal({ "error" => "unauthorized" }, response.parsed_body, token.inspect)
      end

      travel 30.days + 1.minute
      list token: expired

      assert_response 401
      assert_equal({ "error" => "unauthorized" }, response.parsed_body)
    end

    test "buyer gets 403 forbidden" do
      token = create(:session, user: create(:user)).token
      create(:event)

      list token: token

      assert_response 403
      assert_equal({ "error" => "forbidden" }, response.parsed_body)

      list token:, per: "0", cursor: "nope"

      assert_response 403
      assert_equal({ "error" => "forbidden" }, response.parsed_body)
    end

    test "lists in a fixed number of queries" do
      org = create(:user, :organizer)
      token = create(:session, user: org).token
      create_list(:event, 3, organizer: org).each do |event|
        create(:order, event:, status: "paid", amount_cents: 1000)
        create(:order, event:, status: "pending", amount_cents: 1000)
      end

      # session lookup, user load, events with sales
      assert_queries_count(3) { list token: }

      assert_response 200
      assert_equal 3, response.parsed_body["events"].size
    end

    test "a cursor in the pre-refactor format still pages" do
      org = create(:user, :organizer)
      token = create(:session, user: org).token
      older = create(:event, organizer: org, created_at: 2.days.ago)
      newer = create(:event, organizer: org, created_at: 1.day.ago)
      cursor = Rails.application.message_verifier(:organizer_events_cursor)
        .generate([ org.id, newer.reload.created_at.utc.iso8601(6), newer.id ])

      list(token:, per: 1, cursor:)

      assert_response 200
      assert_equal [ older.id ], response.parsed_body["events"].map { _1["id"] }
      assert_nil response.parsed_body["next_cursor"]
    end

    test "per defaults to 10 and is capped at 100" do
      org = create(:user, :organizer)
      token = create(:session, user: org).token
      now = Time.current
      Event.insert_all(101.times.map { |i|
        { organizer_id: org.id, name: "E#{i}", description: "d", venue: "v", starts_at: now + (i + 1).hours,
          time_zone: "UTC", price_cents: 0, capacity: 1, tickets_remaining: 1, status: "published" }
      })

      list token: token

      assert_response 200
      assert_equal 10, response.parsed_body["events"].size

      list token:, per: 1000

      assert_equal 100, response.parsed_body["events"].size
    end

    test "tickets_sold counts tickets, not orders" do
      org = create(:user, :organizer)
      event = create(:event, :published, organizer: org)
      create(:order, event:, status: "paid", quantity: 3, amount_cents: 3000)
      create(:order, event:, status: "paid", amount_cents: 1000)

      list token: create(:session, user: org).token

      assert_response 200
      assert_equal [ 4, 4000 ], response.parsed_body["events"].first.values_at("tickets_sold", "revenue_cents")
    end

    private

    def list(token: nil, **params) = get("/organizer/events", params:, headers: token ? { "Authorization" => "Bearer #{token}" } : {})
  end
end
