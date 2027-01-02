require "test_helper"
require "minitest/mock"

class ExpireOrdersJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include LockHelpers

  self.use_transactional_tests = false

  teardown do
    Order.delete_all
    Event.delete_all
    User.delete_all
  end

  test "expires pending orders past expires_at and returns their tickets" do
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

    assert_equal 3, ExpireOrdersJob.perform_now
    assert_equal(
      %w[expired expired expired pending pending paid cancelled],
      [due, edge, due_b, live, no_expiry, paid, cancelled].map { |order| order.reload.status },
    )
    assert_equal [8, 8], [a.reload.tickets_remaining, b.reload.tickets_remaining]
  end

  test "is idempotent" do
    event = create(:event, capacity: 10, tickets_remaining: 5)
    order = create(:order, event:, quantity: 2, expires_at: 1.minute.ago)
    ExpireOrdersJob.perform_now

    assert_equal 0, ExpireOrdersJob.perform_now
    assert_equal 7, event.reload.tickets_remaining
    assert_equal "expired", order.reload.status
  end

  test "works through more than one batch" do
    event = create(:event, capacity: 10, tickets_remaining: 3)
    orders = Array.new(5) { create(:order, event:, quantity: 1, expires_at: 1.minute.ago) }

    assert_equal 5, ExpireOrdersJob.perform_now(batch_size: 2)
    assert_equal ["expired"] * 5, orders.map { |order| order.reload.status }
    assert_equal 8, event.reload.tickets_remaining
  end

  test "skips an event another transaction holds, without waiting" do
    a = create(:event, capacity: 10, tickets_remaining: 5)
    b = create(:event, capacity: 10, tickets_remaining: 5)
    order_a = create(:order, event: a, quantity: 2, expires_at: 1.minute.ago)
    order_b = create(:order, event: b, quantity: 2, expires_at: 1.minute.ago)
    go = Concurrent::Event.new
    holder = hold_event_lock(a.id, go)
    run = in_thread { ExpireOrdersJob.perform_now }

    # nil if the run blocked on the held event
    assert_equal 1, run.join(2)&.value
    assert_equal ["pending", "expired"], [order_a.reload.status, order_b.reload.status]
    assert_equal [5, 7], [a.reload.tickets_remaining, b.reload.tickets_remaining]

    go.set
    holder.join
    assert_equal 1, ExpireOrdersJob.perform_now
    assert_equal 0, ExpireOrdersJob.perform_now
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
        ExpireOrdersJob.perform_now
      end
    end
    counts = runs.map(&:value)

    counts.each { |count| assert_kind_of Integer, count }
    assert_equal 6, counts.sum
    assert_equal ["expired"] * 6, orders.map { |order| order.reload.status }
    assert_equal [7, 7, 7], events.map { |event| event.reload.tickets_remaining }
  end

  test "skips an order whose pay holds the event, and the pay wins" do
    event = create(:event, capacity: 10, tickets_remaining: 5)
    order = create(:order, event:, quantity: 2, expires_at: 1.minute.ago)
    go = Concurrent::Event.new
    pay = pay_holding_event_lock(order, go)
    run = in_thread { ExpireOrdersJob.perform_now }

    # nil if the run blocked on the pay's locks
    assert_equal 0, run.join(2)&.value
    go.set
    assert_equal 1, pay.value
    assert_equal 0, ExpireOrdersJob.perform_now
    assert_equal "paid", order.reload.status
    assert_equal 5, event.reload.tickets_remaining
  ensure
    go&.set
    [pay, run].compact.each(&:join)
  end

  test "retries on a deadlock" do
    Order.stub(:transaction, ->(*) { raise ActiveRecord::Deadlocked }) do
      ExpireOrdersJob.perform_now
    end

    assert_enqueued_with(job: ExpireOrdersJob)
  end

  test "is scheduled every minute in recurring.yml" do
    schedule = YAML.load_file(Rails.root.join("config/recurring.yml"))

    assert_equal "ExpireOrdersJob", schedule.dig("production", "expire_orders", "class")
    assert_equal "every minute", schedule.dig("production", "expire_orders", "schedule")
  end
end
