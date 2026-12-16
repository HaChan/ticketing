require "test_helper"

class PurchaseTicketTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  test "Race condition" do
    event = Event.create(name: "xxx", tickets_remaining: 1)
    barrier = Concurrent::CyclicBarrier.new(2)

    threads = [
      Thread.new do
        PurchaseTicket.(event_id: event.id, user_id: 1, after_read: ->{barrier.wait 1})
      end,
      Thread.new do
        PurchaseTicket.(event_id: event.id, user_id: 2, after_read: ->{barrier.wait 1})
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
    assert_equal 1, results.select{|r| r.is_a? PurchaseTicket::SoldOut}.length,
      "Expected exactly one thread to raise SoldOut"
  end

  test "Purchase sold out event" do
    event = Event.create(name: "xxx", tickets_remaining: 0)
    begin
      PurchaseTicket.(event_id: event.id, user_id: 1)
    rescue => e
    end
    assert_equal 0, Order.count, "Expected no order to be created"
  end

  test "Error after decrement" do
    event = Event.create(name: "xxx", tickets_remaining: 1)
    begin
      PurchaseTicket.(event_id: event.id, user_id: 1, after_read: ->{raise})
    rescue => e
    end
    assert_equal 0, Order.count, "Expected no order to be created"
  end

  teardown do
    Order.delete_all
    Event.delete_all
  end
end
