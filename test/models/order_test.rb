require "test_helper"

class OrderTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  teardown do
    Order.delete_all
    Event.delete_all
    User.delete_all
  end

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
    freeze_time
    event = create(:event, capacity: 10, tickets_remaining: 10)
    order = create(:order, event:, status: "pending")

    assert_equal true, order.refund_or_cancel
    assert_equal "cancelled", order.reload.status
    assert_equal Time.current, order.cancelled_at
    assert_equal 10, event.reload.tickets_remaining
  end

  test "refund_or_cancel returns the order's quantity" do
    event = create(:event, capacity: 10, tickets_remaining: 5)
    order = create(:order, event:, status: "paid", quantity: 3)

    assert_equal true, order.refund_or_cancel
    assert_equal "refunded", order.reload.status
    assert_equal 8, event.reload.tickets_remaining
  end

  test "cancel! on a stale copy releases the tickets once" do
    event = create(:event, capacity: 10, tickets_remaining: 5)
    order = create(:order, event:, quantity: 2)
    a = Order.find(order.id)
    b = Order.find(order.id)

    assert_equal true, a.cancel!
    assert_equal false, b.cancel!
    assert_equal "cancelled", order.reload.status
    assert_equal 7, event.reload.tickets_remaining
  end

  test "cancel! on a paid order returns false and changes nothing" do
    event = create(:event, capacity: 10, tickets_remaining: 5)
    order = create(:order, event:, status: "paid", quantity: 2)

    assert_equal false, order.cancel!
    assert_equal "paid", order.reload.status
    assert_equal 5, event.reload.tickets_remaining
  end

  test "cancel! waits behind a pay's event lock and doesn't deadlock" do
    assert_waits_behind_pay(&:cancel!)
  end

  test "refund_or_cancel waits behind a pay's event lock and doesn't deadlock" do
    assert_waits_behind_pay(&:refund_or_cancel)
  end

  private

  # Takes the locks in mark_paid's order (event, then order) and runs the block on the same order in between.
  def assert_waits_behind_pay
    event = create(:event, capacity: 10, tickets_remaining: 5)
    order = create(:order, event:, quantity: 2)
    copy = Order.find(order.id) # loaded while pending: a slow thread start mustn't see the paid order
    go = Concurrent::Event.new
    pay = pay_holding_event_lock(order, go)
    cancel = in_thread { yield copy }

    # nil while blocked; a thread that finished early shows what it returned or raised
    assert_nil cancel.join(0.3)&.value
    go.set
    assert_equal [1, false], [pay.value, cancel.value]
    assert_equal "paid", order.reload.status
    assert_equal 5, event.reload.tickets_remaining
  ensure
    go&.set
    [pay, cancel].compact.each(&:join)
  end

  # Returns once the thread holds the event lock; it pays the order after `go` is set.
  def pay_holding_event_lock(order, go)
    locked = Concurrent::Event.new
    thread = in_thread do
      Order.transaction do
        Event.where(id: order.event_id).lock("FOR SHARE").pluck(:id)
        locked.set
        go.wait(5)
        Order.where(id: order.id, status: "pending").update_all(status: "paid")
      end
    end
    assert locked.wait(5), "pay never locked the event"
    thread
  end

  # The thread's value is the block's result, or the error it raised.
  def in_thread
    Thread.new do
      ActiveRecord::Base.connection_pool.with_connection { yield }
    rescue StandardError => e
      e
    end
  end
end
