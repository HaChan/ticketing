class CancelEventOrdersJob < ApplicationJob
  retry_on ActiveRecord::Deadlocked, ActiveRecord::ConnectionNotEstablished,
    wait: :polynomially_longer, attempts: 5

  def perform(event_id:)
    event = Event.find_by(id: event_id)
    return unless event&.cancelled?

    released = event.orders.where(status: %i[paid pending]).find_each.count(&:refund_or_cancel)
    logger.info "CancelEventOrdersJob event_id=#{event_id} released=#{released}"
  end
end
