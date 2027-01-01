require "test_helper"
require "minitest/mock"

class FinishStuckRefundsJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "finishes refunds started over 15 minutes ago, even after the event started, and leaves the rest" do
    freeze_time
    event = create(:event, capacity: 10, tickets_remaining: 5)
    event.update_columns(starts_at: 1.hour.ago)
    stuck = paid_order(event:, quantity: 2, payment_ref: "r_stuck", refund_started_at: 16.minutes.ago)
    left = [
      paid_order(event:, payment_ref: "r_in_flight", refund_started_at: 14.minutes.ago),
      paid_order(event:, payment_ref: "r_unmarked"),
      paid_order(event:, payment_ref: "r_failed", refund_started_at: 1.hour.ago, refund_error: "x"),
    ]
    refs = []

    assert_no_changes -> { left.map { _1.reload.attributes } } do
      PaymentGateway::Fake.stub(:refund, ->(ref) { refs << ref }) { FinishStuckRefundsJob.perform_now }
    end

    assert_equal ["r_stuck"], refs
    stuck.reload
    assert_equal ["refunded", Time.current], [stuck.status, stuck.refunded_at]
    assert_equal 7, event.reload.tickets_remaining
  end

  test "a declined refund is marked failed with its reason and is not retried" do
    order = paid_order(payment_ref: "ref_1", refund_started_at: 16.minutes.ago)
    refs = []
    decline = ->(ref) do
      refs << ref
      raise PaymentGateway::Declined, "charge disputed"
    end

    PaymentGateway::Fake.stub(:refund, decline) { 2.times { FinishStuckRefundsJob.perform_now } }

    order.reload
    assert_equal ["paid", "charge disputed"], [order.status, order.refund_error]
    assert_equal ["ref_1"], refs
    assert_no_enqueued_jobs
  end

  test "retries when the gateway is unavailable" do
    order = paid_order(payment_ref: "ref_1", refund_started_at: 16.minutes.ago)

    PaymentGateway::Fake.stub(:refund, ->(_) { raise PaymentGateway::Unavailable }) do
      FinishStuckRefundsJob.perform_now
    end

    assert_enqueued_with(job: FinishStuckRefundsJob)
    order.reload
    assert_equal "paid", order.status
    assert_not_nil order.refund_started_at
  end

  test "an order the gateway can't reach doesn't stop the later stuck refunds" do
    older = paid_order(payment_ref: "r_down", refund_started_at: 20.minutes.ago)
    newer = paid_order(payment_ref: "r_up", refund_started_at: 16.minutes.ago)
    gateway = ->(ref) { raise PaymentGateway::Unavailable if ref == "r_down" }

    PaymentGateway::Fake.stub(:refund, gateway) { FinishStuckRefundsJob.perform_now }

    assert_equal %w[paid refunded], [older.reload.status, newer.reload.status]
    assert_enqueued_with(job: FinishStuckRefundsJob)
  end

  test "is scheduled every 5 minutes in recurring.yml" do
    schedule = YAML.load_file(Rails.root.join("config/recurring.yml"))

    assert_equal "FinishStuckRefundsJob", schedule.dig("production", "finish_stuck_refunds", "class")
    assert_equal "every 5 minutes", schedule.dig("production", "finish_stuck_refunds", "schedule")
  end

  private

  def paid_order(**attributes) = create(:order, status: "paid", **attributes)
end
