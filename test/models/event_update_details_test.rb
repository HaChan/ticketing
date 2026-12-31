require "test_helper"

class EventUpdateDetailsTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  teardown do
    Order.delete_all
    Event.delete_all
    User.delete_all
  end

  test "lowering capacity while the last ticket is being bought is rejected" do
    event = create(:event, :published, capacity: 10, tickets_remaining: 1)
    loaded = Event.find(event.id)

    result = race(event) { loaded.update_details(capacity: 9) }

    assert_not result
    assert_equal :capacity, loaded.errors.first.attribute
    event.reload
    assert_equal [ 10, 0 ], [ event.capacity, event.tickets_remaining ]
    assert_equal 1, Order.count
  end

  test "raising capacity during a purchase keeps the sale" do
    event = create(:event, :published, capacity: 10, tickets_remaining: 1)
    loaded = Event.find(event.id)

    result = race(event) { loaded.update_details(capacity: 12) }

    assert result
    event.reload
    assert_equal [ 12, 2 ], [ event.capacity, event.tickets_remaining ]
    assert_equal 1, Order.count
  end

  private

  # Runs the block while a purchase has decremented tickets_remaining but not committed.
  def race(event)
    locked = Concurrent::CountDownLatch.new(1)
    buyer = Thread.new do
      PurchaseTicket.(event_id: event.id, user_id: 1, quantity: 1, after_read: -> {
        locked.count_down
        wait_for_lock_waiter
      })
    end
    locked.wait(2)
    yield
  ensure
    buyer&.join
  end

  # Holds the buyer's transaction open until another backend blocks on its row lock, 2s at most.
  def wait_for_lock_waiter
    deadline = 2.seconds.from_now
    until Time.current > deadline || Event.connection.select_value(
      "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'").positive?
      Event.connection.execute("SELECT pg_stat_clear_snapshot()") # pg_stat_activity is snapshotted per transaction
      sleep 0.01
    end
  end
end
