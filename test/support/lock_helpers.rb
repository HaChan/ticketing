module LockHelpers
  # Returns once the thread holds the event lock; it pays the order after `go` is set.
  def pay_holding_event_lock(order, go)
    hold_event_lock(order.event_id, go, lock: "FOR SHARE") do
      Order.where(id: order.id, status: "pending").update_all(status: "paid")
    end
  end

  # Returns once the thread holds the event lock; after `go` is set it runs the block, if any, and commits.
  def hold_event_lock(event_id, go, lock: "FOR NO KEY UPDATE")
    locked = Concurrent::Event.new
    thread = in_thread do
      Order.transaction do
        Event.where(id: event_id).lock(lock).pluck(:id)
        locked.set
        go.wait(5)
        yield if block_given?
      end
    end
    assert locked.wait(5), "event never locked"
    thread
  end

  # The thread's value is the block's result, or the error it raised.
  def in_thread
    Thread.new do
      ActiveRecord::Base.connection_pool.with_connection { yield }
    rescue StandardError => e
      e
    end
  end
end
