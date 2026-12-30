require "test_helper"

class EventsControllerTest < ActionDispatch::IntegrationTest
  setup do
    # daily_revenue's window is relative to "now", so pin it.
    travel_to Time.zone.local(2026, 12, 28, 12)
    @event = create(:event)
  end

  test "returns every day of the last 30 days, zero-filled" do
    get_report

    assert_response 200
    expected_days = (Date.new(2026, 11, 28)..Date.new(2026, 12, 28)).map(&:iso8601)
    assert_equal expected_days, response.parsed_body.keys
    assert response.parsed_body.values.all?(0), "Expected no revenue without orders"
  end

  test "sums paid orders per day" do
    create_order amount_cents: 500, at: 2.days.ago
    create_order amount_cents: 700, at: 2.days.ago
    create_order amount_cents: 300, at: Time.current

    get_report

    assert_equal 1200, response.parsed_body["2026-12-26"]
    assert_equal 300, response.parsed_body["2026-12-28"]
    assert_equal 0, response.parsed_body["2026-12-27"]
  end

  test "counts only paid orders of this event inside the window" do
    e = create(:event, name: "Misc")
    create_order amount_cents: 500, at: 1.days.ago
    create_order amount_cents: 700, at: 2.days.ago, event: e
    create_order amount_cents: 900, at: 31.days.ago
    create_order amount_cents: 1100, at: 3.days.ago, status: "pending"
    create_order amount_cents: 1100, at: 4.days.ago, status: "refunded"
    create_order amount_cents: 1300, at: 30.days.ago.beginning_of_day

    get_report

    assert_equal 500, response.parsed_body["2026-12-27"]
    assert_equal 0, response.parsed_body["2026-12-26"], "Order of other event shouldn't count"
    assert_equal 0, response.parsed_body["2026-12-25"], "Order with status pending shouldn't count"
    assert_equal 0, response.parsed_body["2026-12-24"], "Order with status refunded shouldn't count"
    assert_equal 1300, response.parsed_body["2026-11-28"], "Order at the window start should count"
    refute response.parsed_body.key?("2026-11-27"), "Days before the window shouldn't be reported"
  end

  test "unknown event" do
    token = create(:session, user: @event.organizer).token
    get "/events/0/sales_report", headers: { "Authorization" => "Bearer #{token}" }

    assert_response 404
  end

  test "unknown time zone" do
    get_report time_zone: "Mars/Olympus_Mons"

    assert_response 400
  end

  test "buckets orders by day in the requested time zone" do
    # Vietnam is UTC+7, so its window starts at 2026-11-28 00:00 ICT = 2026-11-27 17:00 UTC.
    create_order amount_cents: 500, at: Time.utc(2026, 12, 26, 20) # 2026-12-27 03:00 ICT
    create_order amount_cents: 700, at: Time.utc(2026, 11, 27, 18) # 2026-11-28 01:00 ICT, inside
    create_order amount_cents: 900, at: Time.utc(2026, 11, 27, 16) # 2026-11-27 23:00 ICT, outside

    get_report time_zone: "Asia/Ho_Chi_Minh"

    assert_response 200
    assert_equal 500, response.parsed_body["2026-12-27"], "Order should land on its Vietnam day"
    assert_equal 0, response.parsed_body["2026-12-26"], "Order shouldn't land on its UTC day"
    assert_equal 700, response.parsed_body["2026-11-28"], "Order after the Vietnam window start should count"
    refute response.parsed_body.key?("2026-11-27"), "Days before the Vietnam window shouldn't be reported"
  end

  test "organizer creates a draft event with tickets_remaining = capacity" do
    org = create(:user, :organizer)
    other = create(:user, :organizer)
    params = valid_params.merge(starts_at: "2027-01-15T19:30:00.123456+07:00", time_zone: "Asia/Ho_Chi_Minh",
      price_cents: 0, capacity: 100)

    assert_difference -> { Event.count }, 1 do
      post_event params.merge(status: "published", tickets_remaining: 5, organizer_id: other.id),
        token: create(:session, user: org).token

      assert_response 201
    end

    assert_equal({
      "id" => Event.last.id, "organizer_id" => org.id, "name" => params[:name], "description" => params[:description],
      "venue" => params[:venue], "starts_at" => "2027-01-15T12:30:00.123456Z", "time_zone" => "Asia/Ho_Chi_Minh",
      "price_cents" => 0, "capacity" => 100, "tickets_remaining" => 100, "status" => "draft"
    }, response.parsed_body)
  end

  test "missing, unknown or expired token gets 401" do
    expired = create(:session, user: create(:user, :organizer)).token

    assert_no_difference -> { Event.count } do
      [ nil, "nope" ].each do |token|
        post_event valid_params, token: token

        assert_response 401, token.inspect
        assert_equal({ "error" => "unauthorized" }, response.parsed_body, token.inspect)
      end

      travel 30.days + 1.minute
      post_event valid_params, token: expired

      assert_response 401
      assert_equal({ "error" => "unauthorized" }, response.parsed_body)
    end
  end

  test "buyer gets 403 forbidden" do
    token = create(:session, user: create(:user)).token

    assert_no_difference -> { Event.count } do
      post_event valid_params, token: token
    end

    assert_response 403
    assert_equal({ "error" => "forbidden" }, response.parsed_body)
  end

  test "invalid or missing field gets 422 invalid_<field>" do
    token = create(:session, user: create(:user, :organizer)).token

    [
      [ :name, "" ],
      [ :description, :missing ],
      [ :venue, "" ],
      [ :starts_at, 1.minute.ago.iso8601 ],
      [ :starts_at, "not-a-date" ],
      [ :time_zone, "Hanoi" ],
      [ :time_zone, "+07:00" ],
      [ :price_cents, -1 ],
      [ :price_cents, "12.5" ],
      [ :price_cents, 2**63 ],
      [ :capacity, 0 ],
      [ :capacity, "abc" ],
      [ :capacity, 2**31 ],
      [ :capacity, :missing ]
    ].each do |field, value|
      params = value == :missing ? valid_params.except(field) : valid_params.merge(field => value)
      row = "#{field}: #{value.inspect}"

      assert_no_difference -> { Event.count }, row do
        post_event params, token: token
      end

      assert_response 422, row
      assert_equal({ "error" => "invalid_#{field}" }, response.parsed_body, row)
    end
  end

  test "organizer edits own event and capacity moves tickets_remaining" do
    org = create(:user, :organizer)
    other = create(:user, :organizer)
    event = create(:event, organizer: org, capacity: 10, tickets_remaining: 4)

    patch_event event, { name: "Renamed", price_cents: 2500, capacity: 15, starts_at: "2027-02-01T20:00:00+07:00",
      status: "published", tickets_remaining: 99, organizer_id: other.id },
      token: create(:session, user: org).token

    assert_response 200
    assert_equal({
      "id" => event.id, "organizer_id" => org.id, "name" => "Renamed", "description" => "Live show",
      "venue" => "Main hall", "starts_at" => "2027-02-01T13:00:00.000000Z", "time_zone" => "UTC",
      "price_cents" => 2500, "capacity" => 15, "tickets_remaining" => 9, "status" => "draft"
    }, response.parsed_body)
    assert_equal 9, event.reload.tickets_remaining
  end

  test "lowering capacity below tickets sold gets 422 and changes nothing" do
    org = create(:user, :organizer)
    event = create(:event, organizer: org, capacity: 10, tickets_remaining: 4)
    token = create(:session, user: org).token

    patch_event event, { name: "Renamed", capacity: 5 }, token: token

    assert_response 422
    assert_equal({ "error" => "invalid_capacity" }, response.parsed_body)
    event.reload
    assert_equal [ "Concert", 10, 4 ], [ event.name, event.capacity, event.tickets_remaining ]

    patch_event event, { capacity: 6 }, token: token

    assert_response 200
    assert_equal [ 6, 0 ], response.parsed_body.values_at("capacity", "tickets_remaining")
  end

  test "another organizer or a buyer gets 404" do
    org = create(:user, :organizer)
    event = create(:event, organizer: org)

    patch_event event, { name: "Mine" }, token: create(:session, user: org).token

    assert_response 200

    [ create(:user, :organizer), create(:user) ].each do |user|
      patch_event event, { name: "Hijacked" }, token: create(:session, user:).token

      assert_response 404, user.role
      assert_empty response.body, user.role
    end

    assert_equal "Mine", event.reload.name
  end

  test "editing with a missing, unknown or expired token gets 401" do
    expired = create(:session, user: create(:user, :organizer)).token

    assert_no_changes -> { @event.reload.name } do
      [ nil, "nope" ].each do |token|
        patch_event @event, { name: "Hijacked" }, token: token

        assert_response 401, token.inspect
        assert_equal({ "error" => "unauthorized" }, response.parsed_body, token.inspect)
      end

      travel 30.days + 1.minute
      patch_event @event, { name: "Hijacked" }, token: expired

      assert_response 401
      assert_equal({ "error" => "unauthorized" }, response.parsed_body)
    end
  end

  test "editing with an invalid field gets 422 invalid_<field> and changes nothing" do
    org = create(:user, :organizer)
    event = create(:event, organizer: org)
    token = create(:session, user: org).token

    [
      [ :name, "" ],
      [ :venue, "" ],
      [ :starts_at, 1.minute.ago.iso8601 ],
      [ :time_zone, "Hanoi" ],
      [ :price_cents, -1 ],
      [ :capacity, 0 ],
      [ :capacity, "abc" ],
      [ :capacity, nil ],
      [ :capacity, 2**31 ]
    ].each do |field, value|
      row = "#{field}: #{value.inspect}"

      assert_no_changes -> { event.reload.updated_at }, row do
        patch_event event, { field => value }, token: token
      end

      assert_response 422, row
      assert_equal({ "error" => "invalid_#{field}" }, response.parsed_body, row)
    end
  end

  test "changing price_cents leaves existing orders unchanged" do
    org = create(:user, :organizer)
    event = create(:event, organizer: org, price_cents: 1000)
    order = create(:order, event:, status: "paid", amount_cents: 1000)

    assert_no_changes -> { order.reload.updated_at } do
      patch_event event, { price_cents: 2500 }, token: create(:session, user: org).token
    end

    assert_response 200
    assert_equal 2500, response.parsed_body["price_cents"]
    assert_equal 1000, order.reload.amount_cents
  end

  test "event that already started can be edited without touching starts_at" do
    org = create(:user, :organizer)
    event = create(:event, organizer: org, starts_at: 1.day.from_now)
    token = create(:session, user: org).token
    travel 2.days

    patch_event event, { name: "Late rename" }, token: token

    assert_response 200
    assert_equal "Late rename", response.parsed_body["name"]
  end

  test "sales report with a missing, unknown or expired token gets 401" do
    expired = create(:session, user: @event.organizer).token

    [ nil, "nope" ].each do |token|
      get_report token: token

      assert_response 401, token.inspect
      assert_equal({ "error" => "unauthorized" }, response.parsed_body, token.inspect)
    end

    travel 30.days + 1.minute
    get_report token: expired

    assert_response 401
    assert_equal({ "error" => "unauthorized" }, response.parsed_body)
  end

  test "another organizer or a buyer gets 404 on the sales report, even with an unknown time zone" do
    get_report

    assert_response 200

    [ create(:user, :organizer), create(:user) ].each do |user|
      [ {}, { time_zone: "Mars/Olympus_Mons" } ].each do |params|
        row = "#{user.role} #{params}"

        get_report token: create(:session, user:).token, **params

        assert_response 404, row
        assert_empty response.body, row
      end
    end
  end

  test "without time_zone the report uses the event's time zone" do
    event = create(:event, time_zone: "Asia/Ho_Chi_Minh")
    create_order(amount_cents: 500, at: Time.utc(2026, 12, 26, 20), event:) # 2026-12-27 03:00 ICT
    create_order(amount_cents: 700, at: Time.utc(2026, 11, 27, 18), event:) # 2026-11-28 01:00 ICT, inside
    create_order(amount_cents: 900, at: Time.utc(2026, 11, 27, 16), event:) # 2026-11-27 23:00 ICT, outside

    get_report event

    assert_response 200
    assert_equal 500, response.parsed_body["2026-12-27"], "Order should land on the event's day"
    assert_equal 0, response.parsed_body["2026-12-26"], "Order shouldn't land on its UTC day"
    assert_equal 700, response.parsed_body["2026-11-28"], "Order after the event-zone window start should count"
    refute response.parsed_body.key?("2026-11-27"), "Days before the event-zone window shouldn't be reported"

    get_report event, time_zone: "UTC"

    assert_equal 500, response.parsed_body["2026-12-26"], "Explicit zone should override the event's"
  end

  test "anyone gets a published event, without organizer_id" do
    org = create(:user, :organizer)
    event = create(:event, organizer: org, status: "published", starts_at: Time.utc(2027, 1, 15, 12, 30, 0.123456r),
      time_zone: "Asia/Ho_Chi_Minh", price_cents: 2500, capacity: 100, tickets_remaining: 40)
    tokens = [ nil, "nope", create(:session).token, create(:session, user: create(:user, :organizer)).token,
      create(:session, user: org).token ]

    tokens.each do |token|
      get_event event, token: token

      assert_response 200, token.inspect
      assert_equal({
        "id" => event.id, "name" => "Concert", "description" => "Live show", "venue" => "Main hall",
        "starts_at" => "2027-01-15T12:30:00.123456Z", "time_zone" => "Asia/Ho_Chi_Minh", "price_cents" => 2500,
        "capacity" => 100, "tickets_remaining" => 40, "status" => "published"
      }, response.parsed_body, token.inspect)
    end
  end

  test "published event that already started is still shown" do
    event = create(:event, status: "published", starts_at: 1.day.from_now)
    travel 2.days

    get_event event

    assert_response 200
    assert_equal event.id, response.parsed_body["id"]
  end

  test "cancelled event is shown to anyone as cancelled" do
    event = create(:event, status: "cancelled")

    get_event event

    assert_response 200
    assert_equal "cancelled", response.parsed_body["status"]
  end

  test "draft is 404 to everyone but its organizer, same as an unknown id" do
    org = create(:user, :organizer)
    draft = create(:event, organizer: org)
    expired = create(:session, user: org).token

    get_event draft, token: create(:session, user: org).token

    assert_response 200
    assert_equal [ draft.id, "draft" ], response.parsed_body.values_at("id", "status")
    refute response.parsed_body.key?("organizer_id")

    [ nil, "nope", create(:session).token, create(:session, user: create(:user, :organizer)).token ].each do |token|
      get_event draft, token: token

      assert_response 404, token.inspect
      assert_empty response.body, token.inspect
    end

    get "/events/0"

    assert_response 404
    assert_empty response.body

    travel 30.days + 1.minute
    get_event draft, token: expired

    assert_response 404
    assert_empty response.body
  end

  private

  def valid_params
    { name: "Gig", description: "Live show", venue: "Main hall", starts_at: 1.month.from_now.iso8601,
      time_zone: "UTC", price_cents: 1000, capacity: 10 }
  end

  def post_event(params, token: nil)
    headers = token ? { "Authorization" => "Bearer #{token}" } : {}
    post "/events", params:, headers:, as: :json
  end

  def patch_event(event, params, token: nil)
    headers = token ? { "Authorization" => "Bearer #{token}" } : {}
    patch "/events/#{event.id}", params:, headers:, as: :json
  end

  def get_report(event = @event, token: create(:session, user: event.organizer).token, **params)
    headers = token ? { "Authorization" => "Bearer #{token}" } : {}
    get "/events/#{event.id}/sales_report", params:, headers:
  end

  def get_event(event, token: nil)
    headers = token ? { "Authorization" => "Bearer #{token}" } : {}
    get "/events/#{event.id}", headers:
  end

  def create_order(amount_cents:, at:, status: "paid", event: @event, user_id: 1)
    create(:order, event:, user_id:, status:, amount_cents:, created_at: at)
  end
end
