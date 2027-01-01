require "test_helper"
require "minitest/mock"

class CancelEventOrdersJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @event = create(:event, :published, capacity: 10, tickets_remaining: 5)
  end

  test "refunds paid orders through the gateway and cancels pending ones" do
    paid = ["r1", "r2"].map { paid_order(payment_ref: _1) }
    pending = create(:order, event: @event)
    refs = []

    PaymentGateway::Fake.stub(:refund, ->(ref) { refs << ref }) { perform }

    assert_equal ["r1", "r2"], refs.sort
    paid.each do |order|
      order.reload
      assert_equal "refunded", order.status
      assert_not_nil order.refunded_at
    end
    assert_equal "cancelled", pending.reload.status
    assert_equal 8, @event.reload.tickets_remaining
  end

  test "on a started event leaves unstarted paid orders paid, finishes started ones, cancels pending and logs" do
    @event.update_columns(starts_at: 1.hour.ago)
    a = paid_order(payment_ref: "r_a")
    b = paid_order(payment_ref: "r_b", refund_started_at: 2.hours.ago)
    pending = create(:order, event: @event)
    refs = []

    log = capture_job_log do
      PaymentGateway::Fake.stub(:refund, ->(ref) { refs << ref }) { perform }
    end

    a.reload
    assert_equal ["paid", nil], [a.status, a.refund_started_at]
    assert_equal ["r_b"], refs
    assert_equal "refunded", b.reload.status
    assert_equal "cancelled", pending.reload.status
    assert_includes log, "refunded=1 cancelled=1 skipped=1 failed=0"
  end

  test "gateway unavailable retries the job and leaves every paid order started for the sweep" do
    paid = ["r1", "r2"].map { paid_order(payment_ref: _1) }

    PaymentGateway::Fake.stub(:refund, ->(_) { raise PaymentGateway::Unavailable }) { perform }

    assert_enqueued_with(job: CancelEventOrdersJob)
    paid.each do |order|
      order.reload
      assert_equal "paid", order.status
      assert_not_nil order.refund_started_at
    end
  end

  test "an event cancelled before its start refunds paid orders even when the job runs after the start" do
    @event.update_columns(starts_at: 1.hour.from_now)
    paid = paid_order(payment_ref: "r1")
    @event.cancel!
    refs = []

    travel 2.hours do
      PaymentGateway::Fake.stub(:refund, ->(ref) { refs << ref }) do
        CancelEventOrdersJob.perform_now(event_id: @event.id)
      end
    end

    assert_equal ["r1"], refs
    assert_equal "refunded", paid.reload.status
  end

  test "a declined refund counts as failed and the job goes on" do
    declined = paid_order(payment_ref: "r1")
    refunded = paid_order(payment_ref: "r2")
    refund = ->(ref) { raise PaymentGateway::Declined, "charge disputed" if ref == "r1" }

    log = capture_job_log do
      PaymentGateway::Fake.stub(:refund, refund) { perform }
    end

    declined.reload
    assert_equal ["paid", "charge disputed"], [declined.status, declined.refund_error]
    assert_equal "refunded", refunded.reload.status
    assert_no_enqueued_jobs
    assert_includes log, "failed=1"
  end

  private

  def perform
    @event.cancel!
    CancelEventOrdersJob.perform_now(event_id: @event.id)
  end

  def paid_order(**attributes) = create(:order, event: @event, status: "paid", **attributes)

  def capture_job_log
    io = StringIO.new
    original = ActiveJob::Base.logger
    ActiveJob::Base.logger = ActiveSupport::TaggedLogging.new(ActiveSupport::Logger.new(io))
    yield
    io.string
  ensure
    ActiveJob::Base.logger = original
  end
end
