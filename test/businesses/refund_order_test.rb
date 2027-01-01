require "test_helper"
require "minitest/mock"

class RefundOrderTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  setup do
    @event = create(:event, :published, capacity: 10, tickets_remaining: 8)
    @order = create(:order, event: @event, status: "paid", quantity: 2, payment_ref: "ref_1")
  end

  teardown do
    Order.delete_all
    Event.delete_all
    User.delete_all
  end

  test "the refund is stamped started and no transaction is open during the gateway refund" do
    open_during_refund = started_at = nil
    refund = ->(_) do
      open_during_refund = ActiveRecord::Base.lease_connection.transaction_open?
      started_at = Order.find(@order.id).refund_started_at
    end

    PaymentGateway::Fake.stub(:refund, refund) { RefundOrder.(order: Order.find(@order.id)) }

    assert_equal false, open_during_refund
    assert_not_nil started_at
  end

  test "two refunds at once return the tickets once and both answer refunded" do
    barrier = Concurrent::CyclicBarrier.new(2)
    refs = Queue.new
    refund = ->(ref) do
      refs << ref
      barrier.wait(5)
    end

    results = PaymentGateway::Fake.stub(:refund, refund) do
      Array.new(2) do
        Thread.new do
          ActiveRecord::Base.connection_pool.with_connection { RefundOrder.(order: Order.find(@order.id)) }
        end
      end.map(&:value)
    end

    assert_equal ["refunded", "refunded"], results.map(&:status)
    assert_equal 10, @event.reload.tickets_remaining
    assert_equal ["ref_1", "ref_1"], Array.new(refs.size) { refs.pop }
  end

  test "a crash after the gateway refund is finished by the sweep" do
    order = Order.find(@order.id)
    crash = -> { raise ActiveRecord::StatementInvalid, "connection lost" }
    refs = []

    PaymentGateway::Fake.stub(:refund, ->(ref) { refs << ref }) do
      order.stub(:mark_refunded, crash) do
        assert_raises(ActiveRecord::StatementInvalid) { RefundOrder.(order:) }
      end

      @order.reload
      assert_equal "paid", @order.status
      assert_not_nil @order.refund_started_at
      assert_equal 8, @event.reload.tickets_remaining

      travel 16.minutes
      FinishStuckRefundsJob.perform_now
    end

    assert_equal "refunded", @order.reload.status
    assert_equal 10, @event.reload.tickets_remaining
    assert_equal ["ref_1", "ref_1"], refs
  end
end
