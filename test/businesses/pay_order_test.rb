require "test_helper"
require "minitest/mock"

class PayOrderTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  setup do
    @event = create(:event, :published, capacity: 10, tickets_remaining: 8)
    @order = create(:order, event: @event, quantity: 2, amount_cents: 2000)
  end

  teardown do
    OrphanedPayment.delete_all
    Order.delete_all
    Event.delete_all
    Session.delete_all
    User.delete_all
  end

  test "no transaction is open during the charge" do
    open_during_charge = nil
    charge = ->(**) do
      open_during_charge = ActiveRecord::Base.lease_connection.transaction_open?
      "ref"
    end

    PaymentGateway::Fake.stub(:charge, charge) { pay }

    assert_equal false, open_during_charge
  end

  test "a charge is recorded as an orphan when marking the order paid raises" do
    order = Order.find(@order.id)
    mark_paid = ->(_ref) { raise ActiveRecord::StatementInvalid, "connection lost" }

    PaymentGateway::Fake.stub(:charge, ->(**) { "ref_x" }) do
      order.stub(:mark_paid, mark_paid) do
        assert_raises(ActiveRecord::StatementInvalid) { PayOrder.(order:, payment_token: "tok_ok") }
      end
    end

    assert_equal ["ref_x"], orphan_refs
    assert @order.reload.pending?
  end

  test "charges the amount snapshot, not the current price" do
    @event.update_columns(price_cents: 5000)
    charged = nil
    charge = ->(**args) do
      charged = args
      "ref"
    end

    PaymentGateway::Fake.stub(:charge, charge) { pay }

    assert_equal 2000, charged[:amount_cents]
  end

  test "expires_at passing during the charge loses" do
    @order.update_columns(expires_at: 1.minute.from_now)
    charge = ->(**) do
      travel 2.minutes
      "ref_late"
    end

    PaymentGateway::Fake.stub(:charge, charge) do
      assert_raises(PayOrder::NotPayable) { pay }
    end

    assert_equal ["pending", nil], [@order.reload.status, @order.paid_at]
    assert_equal ["ref_late"], orphan_refs
  end

  test "order cancelled during the charge loses" do
    charge = ->(**) do
      Order.find(@order.id).refund_or_cancel
      "ref_cancelled"
    end

    PaymentGateway::Fake.stub(:charge, charge) do
      assert_raises(PayOrder::NotPayable) { pay }
    end

    assert_equal "cancelled", @order.reload.status
    assert_equal 10, @event.reload.tickets_remaining
    assert_equal ["ref_cancelled"], orphan_refs
  end

  test "event cancelled during the charge loses" do
    charge = ->(**) do
      Event.where(id: @event.id).update_all(status: "cancelled")
      "ref_event"
    end

    PaymentGateway::Fake.stub(:charge, charge) do
      assert_raises(PayOrder::NotPayable) { pay }
    end

    assert_equal "pending", @order.reload.status
    assert_equal ["ref_event"], orphan_refs
  end

  test "a pay waits for an in-flight event cancel and then loses" do
    locked = Concurrent::Event.new
    release = Concurrent::Event.new
    cancel = Thread.new do
      Event.transaction do
        Event.where(id: @event.id).update_all(status: "cancelled")
        locked.set
        release.wait(5)
      end
    end
    assert locked.wait(5), "The cancel never took the event row"
    payment = Thread.new do
      PayOrder.(order: Order.find(@order.id), payment_token: "tok_ok")
    rescue PayOrder::NotPayable => e
      e
    end

    assert_nil payment.join(0.3), "Expected the pay to wait for the cancel to commit"
    release.set

    assert_kind_of PayOrder::NotPayable, payment.value
    assert_not_equal "paid", @order.reload.status
    assert_equal 1, OrphanedPayment.count
  ensure
    release.set
    cancel&.join
    payment&.join
  end

  test "another pay winning during the charge answers paid and orphans this charge" do
    charge = ->(**) do
      Order.where(id: @order.id).update_all(status: "paid", paid_at: Time.current, payment_ref: "ref_winner")
      "ref_loser"
    end

    result = PaymentGateway::Fake.stub(:charge, charge) { pay }

    assert_equal ["paid", "ref_winner"], [result.status, result.payment_ref]
    assert_equal ["ref_loser"], orphan_refs
  end

  test "pay racing an expiry: exactly one wins" do
    barrier = Concurrent::CyclicBarrier.new(2)
    charge = ->(**) do
      barrier.wait(1)
      "ref_race"
    end

    result, expired = PaymentGateway::Fake.stub(:charge, charge) do
      payment = Thread.new do
        pay
      rescue PayOrder::NotPayable => e
        e
      end
      expiry = Thread.new do
        barrier.wait(1)
        Order.where(id: @order.id, status: "pending").update_all(status: "expired")
      end
      [payment.value, expiry.value]
    end

    paid = result.is_a?(Order) && result.paid?
    assert_equal 1, expired + (paid ? 1 : 0), "Expected exactly one winner"
    if paid
      assert_empty orphan_refs
    else
      assert_kind_of PayOrder::NotPayable, result
      assert_equal ["ref_race"], orphan_refs
    end
  end

  private

  def pay = PayOrder.(order: Order.find(@order.id), payment_token: "tok_ok")

  def orphan_refs = OrphanedPayment.pluck(:payment_ref)
end
