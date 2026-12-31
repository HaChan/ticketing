require "test_helper"

class OrderTest < ActiveSupport::TestCase
  test "refund_or_cancel on a stale copy releases the ticket only once" do
    event = create(:event, capacity: 10, tickets_remaining: 5)
    order = create(:order, event:, status: "paid")
    a = Order.find(order.id)
    b = Order.find(order.id)

    assert_equal true, a.refund_or_cancel
    assert_equal false, b.refund_or_cancel
    assert_equal "refunded", order.reload.status
    assert_equal 6, event.reload.tickets_remaining
  end

  test "refund_or_cancel at full stock cancels the order and keeps stock at capacity" do
    event = create(:event, capacity: 10, tickets_remaining: 10)
    order = create(:order, event:, status: "pending")

    assert_equal true, order.refund_or_cancel
    assert_equal "cancelled", order.reload.status
    assert_equal 10, event.reload.tickets_remaining
  end

  test "refund_or_cancel returns the order's quantity" do
    event = create(:event, capacity: 10, tickets_remaining: 5)
    order = create(:order, event:, status: "paid", quantity: 3)

    assert_equal true, order.refund_or_cancel
    assert_equal "refunded", order.reload.status
    assert_equal 8, event.reload.tickets_remaining
  end
end
