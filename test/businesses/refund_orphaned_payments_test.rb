require "test_helper"
require "minitest/mock"
require "rake"

class RefundOrphanedPaymentsTest < ActiveSupport::TestCase
  test "refunds each unrefunded orphan once and marks it refunded" do
    orphans = create_list(:orphaned_payment, 2)
    create(:orphaned_payment, refunded_at: 1.day.ago)
    refunded = []

    counts = PaymentGateway::Fake.stub(:refund, ->(ref) { refunded << ref }) do
      2.times.map { RefundOrphanedPayments.() }
    end

    assert_equal orphans.map(&:payment_ref).sort, refunded.sort
    assert orphans.all? { _1.reload.refunded_at }, "Expected both orphans marked refunded"
    assert_equal [2, 0], counts
  end

  test "never refunds the charge that paid its order" do
    order = create(:order, status: "paid", payment_ref: "r1")
    create(:orphaned_payment, order:, payment_ref: "r1")
    refunded = []

    PaymentGateway::Fake.stub(:refund, ->(ref) { refunded << ref }) { RefundOrphanedPayments.() }

    assert_empty refunded
  end

  test "a gateway error leaves the orphan for the next run" do
    orphan = create(:orphaned_payment)

    PaymentGateway::Fake.stub(:refund, ->(_) { raise PaymentGateway::Unavailable }) do
      assert_raises(PaymentGateway::Unavailable) { RefundOrphanedPayments.() }
    end
    assert_nil orphan.reload.refunded_at

    PaymentGateway::Fake.stub(:refund, ->(_) { }) { RefundOrphanedPayments.() }
    assert_not_nil orphan.reload.refunded_at
  end

  test "the rake task refunds orphans" do
    Rails.application.load_tasks unless Rake::Task.task_defined?("environment")
    orphan = create(:orphaned_payment)

    capture_io { Rake::Task["payments:refund_orphans"].invoke }

    assert_not_nil orphan.reload.refunded_at
  end
end
