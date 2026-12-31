require "test_helper"

class PurchaseTicketTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  test "Race condition" do
    event = create(:event, :published, tickets_remaining: 1)
    barrier = Concurrent::CyclicBarrier.new(2)

    threads = [
      Thread.new do
        PurchaseTicket.(event_id: event.id, user_id: 1, quantity: 1, after_read: -> { barrier.wait 1 })
      end,
      Thread.new do
        PurchaseTicket.(event_id: event.id, user_id: 2, quantity: 1, after_read: -> { barrier.wait 1 })
      end
    ]
    results = threads.map do |t|
      begin
        t.value
      rescue PurchaseTicket::SoldOut => e
        e
      end
    end

    assert_equal 1, Order.count, "Expected exactly one order to be created"
    assert_equal 1, results.select { |r| r.is_a? PurchaseTicket::SoldOut }.length,
      "Expected exactly one thread to raise SoldOut"
  end

  test "Race for the last tickets with quantity 2" do
    event = create(:event, :published, tickets_remaining: 3)
    barrier = Concurrent::CyclicBarrier.new(2)

    threads = [ 1, 2 ].map do |user_id|
      Thread.new do
        PurchaseTicket.(event_id: event.id, user_id:, quantity: 2, after_read: -> { barrier.wait 1 })
      end
    end
    results = threads.map do |t|
      t.value
    rescue PurchaseTicket::SoldOut => e
      e
    end

    assert_equal [ [ 2, "pending" ] ], Order.pluck(:quantity, :status)
    assert_equal 1, results.count { _1.is_a?(PurchaseTicket::SoldOut) }
    assert_equal 1, event.reload.tickets_remaining
  end

  test "Purchase sold out event" do
    event = create(:event, :published, tickets_remaining: 0)
    assert_raises(PurchaseTicket::SoldOut) { PurchaseTicket.(event_id: event.id, user_id: 1, quantity: 1) }
    assert_equal 0, Order.count, "Expected no order to be created"
  end

  test "Error after decrement" do
    event = create(:event, :published, tickets_remaining: 1)
    assert_raises(RuntimeError) { PurchaseTicket.(event_id: event.id, user_id: 1, quantity: 1, after_read: -> { raise }) }
    assert_equal 0, Order.count, "Expected no order to be created"
    assert_equal 1, event.reload.tickets_remaining
  end

  teardown do
    Order.delete_all
    Event.delete_all
    User.delete_all
  end
end
