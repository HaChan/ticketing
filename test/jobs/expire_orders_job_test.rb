require "test_helper"
require "minitest/mock"

class ExpireOrdersJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "expires due orders" do
    event = create(:event, capacity: 10, tickets_remaining: 5)
    order = create(:order, event:, quantity: 2, expires_at: 1.minute.ago)

    ExpireOrdersJob.perform_now

    assert_equal "expired", order.reload.status
    assert_equal 7, event.reload.tickets_remaining
  end

  test "retries on a deadlock" do
    Order.stub(:expire_due, -> { raise ActiveRecord::Deadlocked }) do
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
