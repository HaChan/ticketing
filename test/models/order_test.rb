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

  test "expire_due expires pending orders past expires_at and returns their tickets" do
    freeze_time
    a = create(:event, capacity: 10, tickets_remaining: 5)
    due = create(:order, event: a, quantity: 2, expires_at: 1.minute.ago)
    edge = create(:order, event: a, quantity: 1, expires_at: Time.current)
    live = create(:order, event: a, quantity: 1, expires_at: 15.minutes.from_now)
    no_expiry = create(:order, event: a, quantity: 1, expires_at: nil)
    paid = create(:order, event: a, quantity: 1, status: "paid", expires_at: 1.minute.ago)
    cancelled = create(:order, event: a, quantity: 1, status: "cancelled", expires_at: 1.minute.ago)
    b = create(:event, capacity: 10, tickets_remaining: 5)
    due_b = create(:order, event: b, quantity: 3, expires_at: 1.minute.ago)

    assert_equal 3, Order.expire_due
    assert_equal(
      %w[expired expired expired pending pending paid cancelled],
      [due, edge, due_b, live, no_expiry, paid, cancelled].map { |order| order.reload.status },
    )
    assert_equal [8, 8], [a.reload.tickets_remaining, b.reload.tickets_remaining]
  end

  test "expire_due is idempotent" do
    event = create(:event, capacity: 10, tickets_remaining: 5)
    order = create(:order, event:, quantity: 2, expires_at: 1.minute.ago)
    Order.expire_due

    assert_equal 0, Order.expire_due
    assert_equal 7, event.reload.tickets_remaining
    assert_equal "expired", order.reload.status
  end

  test "expire_due works through more than one batch" do
    event = create(:event, capacity: 10, tickets_remaining: 3)
    orders = Array.new(5) { create(:order, event:, quantity: 1, expires_at: 1.minute.ago) }

    assert_equal 5, Order.expire_due(batch_size: 2)
    assert_equal ["expired"] * 5, orders.map { |order| order.reload.status }
    assert_equal 8, event.reload.tickets_remaining
  end

  test "an expired order can't be paid" do
    order = create(:order, expires_at: 1.minute.ago)
    Order.expire_due

    assert_equal false, Order.find(order.id).mark_paid("ref_late")
    assert_equal "expired", order.reload.status
    assert_nil order.payment_ref
  end

  test "expire_due skips an event another transaction holds, without waiting" do
    a = create(:event, capacity: 10, tickets_remaining: 5)
    b = create(:event, capacity: 10, tickets_remaining: 5)
    order_a = create(:order, event: a, quantity: 2, expires_at: 1.minute.ago)
    order_b = create(:order, event: b, quantity: 2, expires_at: 1.minute.ago)
    go = Concurrent::Event.new
    holder = hold_event_lock(a.id, go)
    run = in_thread { Order.expire_due }

    # nil if the run blocked on the held event
    assert_equal 1, run.join(2)&.value
    assert_equal ["pending", "expired"], [order_a.reload.status, order_b.reload.status]
    assert_equal [5, 7], [a.reload.tickets_remaining, b.reload.tickets_remaining]

    go.set
    holder.join
    assert_equal 1, Order.expire_due
    assert_equal 0, Order.expire_due
    assert_equal "expired", order_a.reload.status
    assert_equal 7, a.reload.tickets_remaining
  ensure
    go&.set
    [holder, run].compact.each(&:join)
  end

  test "two concurrent expiry runs release each order once" do
    events = Array.new(3) { create(:event, capacity: 10, tickets_remaining: 5) }
    orders = events.flat_map do |event|
      Array.new(2) { create(:order, event:, quantity: 1, expires_at: 1.minute.ago) }
    end
    barrier = Concurrent::CyclicBarrier.new(2)

    runs = Array.new(2) do
      in_thread do
        barrier.wait(1)
        Order.expire_due
      end
    end
    counts = runs.map(&:value)

    counts.each { |count| assert_kind_of Integer, count }
    assert_equal 6, counts.sum
    assert_equal ["expired"] * 6, orders.map { |order| order.reload.status }
    assert_equal [7, 7, 7], events.map { |event| event.reload.tickets_remaining }
  end

  test "expire_due skips an order whose pay holds the event, and the pay wins" do
    event = create(:event, capacity: 10, tickets_remaining: 5)
    order = create(:order, event:, quantity: 2, expires_at: 1.minute.ago)
    go = Concurrent::Event.new
    pay = pay_holding_event_lock(order, go)
    run = in_thread { Order.expire_due }

    # nil if the run blocked on the pay's locks
    assert_equal 0, run.join(2)&.value
    go.set
    assert_equal 1, pay.value
    assert_equal 0, Order.expire_due
    assert_equal "paid", order.reload.status
    assert_equal 5, event.reload.tickets_remaining
  ensure
    go&.set
    [pay, run].compact.each(&:join)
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
    hold_event_lock(order.event_id, go, lock: "FOR SHARE") do
      Order.where(id: order.id, status: "pending").update_all(status: "paid")
    end
  end

  # Returns once the thread holds the event lock; after `go` is set it runs the block, if any, and commits.
  def hold_event_lock(event_id, go, lock: "FOR NO KEY UPDATE")
    locked = Concurrent::Event.new
    thread = in_thread do
      Order.transaction do
        Event.where(id: event_id).lock(lock).pluck(:id)
        locked.set
        go.wait(5)
        yield if block_given?
      end
    end
    assert locked.wait(5), "event never locked"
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
