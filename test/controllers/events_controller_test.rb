require "test_helper"

class EventsControllerTest < ActionDispatch::IntegrationTest
  setup do
    # daily_revenue's window is relative to "now", so pin it.
    travel_to Time.zone.local(2026, 12, 28, 12)
    @event = Event.create!(name: "Concert", tickets_remaining: 10)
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
    e = Event.create!(name: "Misc", tickets_remaining: 20)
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
    get "/events/0/sales_report"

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

  private

  def get_report(event = @event, **params) = get("/events/#{event.id}/sales_report", params:)

  def create_order(amount_cents:, at:, status: "paid", event: @event, user_id: 1)
    Order.create!(event:, user_id:, status:, amount_cents:, created_at: at)
  end
end
