class ExpireOrdersJob < ApplicationJob
  retry_on ActiveRecord::Deadlocked, ActiveRecord::ConnectionNotEstablished,
    wait: :polynomially_longer, attempts: 5

  def perform(batch_size: 100)
    now = Time.current
    expired = 0
    loop do
      count = Order.transaction { expire_batch(now, batch_size) }
      break if count.zero?

      expired += count
    end
    logger.info "ExpireOrdersJob expired=#{expired}"
    expired
  end

  private

  def expire_batch(now, batch_size)
    due = Order.pending.where(expires_at: ..now)
    event_ids = Event.where(id: due.select(:event_id)).limit(batch_size)
      .lock("FOR NO KEY UPDATE SKIP LOCKED").pluck(:id)
    due.where(event_id: event_ids).limit(batch_size).lock("FOR UPDATE SKIP LOCKED").to_a.count(&:expire!)
  end
end
