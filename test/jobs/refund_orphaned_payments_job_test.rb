require "test_helper"
require "minitest/mock"

class RefundOrphanedPaymentsJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "refunds orphans" do
    orphan = create(:orphaned_payment)

    RefundOrphanedPaymentsJob.perform_now

    assert_not_nil orphan.reload.refunded_at
  end

  test "retries when the gateway is unavailable" do
    orphan = create(:orphaned_payment)

    PaymentGateway::Fake.stub(:refund, ->(_) { raise PaymentGateway::Unavailable }) do
      RefundOrphanedPaymentsJob.perform_now
    end

    assert_enqueued_with(job: RefundOrphanedPaymentsJob)
    assert_nil orphan.reload.refunded_at
  end

  test "is scheduled in recurring.yml" do
    schedule = YAML.load_file(Rails.root.join("config/recurring.yml"))

    assert_equal "RefundOrphanedPaymentsJob", schedule.dig("production", "refund_orphaned_payments", "class")
  end
end
