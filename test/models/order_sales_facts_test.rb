require "test_helper"

class OrderSalesFactsTest < ActiveSupport::TestCase
  setup do
    travel_to Time.utc(2026, 12, 28, 12)
    @event = create(:event)
  end

  test "sales_facts counts paid orders and derives total, best day, no-sales days and average" do
    paid_order 500, at: 2.days.ago
    paid_order 700, at: 2.days.ago
    paid_order 300, at: Time.current
    create(:order, event: @event, status: "pending", amount_cents: 900, created_at: 1.day.ago)

    days = (Date.new(2026, 11, 28)..Date.new(2026, 12, 28)).to_h { [_1.iso8601, 0] }
    days.merge!("2026-12-26" => 1200, "2026-12-28" => 300)
    assert_equal({
      "time_zone" => "Etc/UTC", "since" => 30, "daily_revenue" => days, "total_cents" => 1500,
      "best_day" => "2026-12-26", "no_sales_days" => 29, "average_cents" => 48,
    }, facts,)
  end

  test "best day tie goes to the earliest day and the average rounds half up" do
    paid_order 100, at: 1.day.ago
    paid_order 100, at: Time.current

    assert_equal ["2026-12-27", 100], facts(since: 1).values_at("best_day", "average_cents")

    @event = create(:event)
    paid_order 1, at: Time.current

    assert_equal 1, facts(since: 1)["average_cents"]
  end

  test "with no sales, best day is the first day and every day counts as no-sales" do
    assert_equal ["2026-11-28", 31, 0, 0],
      facts.values_at("best_day", "no_sales_days", "total_cents", "average_cents")
  end

  private

  def facts(since: 30) = Order.sales_facts(@event.id, since:, time_zone: ActiveSupport::TimeZone["UTC"])

  def paid_order(amount_cents, at:) = create(:order, event: @event, status: "paid", amount_cents:, created_at: at)
end
