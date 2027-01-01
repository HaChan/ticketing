class CancelEventOrdersJob < ApplicationJob
  retry_on PaymentGateway::Unavailable, ActiveRecord::Deadlocked, ActiveRecord::ConnectionNotEstablished,
    wait: :polynomially_longer, attempts: 5

  def perform(event_id:)
    event = Event.find_by(id: event_id)
    return unless event&.cancelled?

    # Event#cancel! stamped the refunds, so FinishStuckRefundsJob finishes any this job never reaches.
    counts = event.orders.where(status: %i[paid pending]).find_each.map { settle(_1) }.tally
    logger.info "CancelEventOrdersJob event_id=#{event_id} " +
      %i[refunded cancelled skipped failed].map { "#{_1}=#{counts[_1].to_i}" }.join(" ")
  end

  private

  def settle(order)
    return order.cancel! ? :cancelled : :skipped if order.pending?

    RefundOrder.(order:)
    :refunded
  rescue RefundOrder::NotRefundable
    :skipped
  rescue RefundOrder::Failed
    :failed
  end
end
