class FinishStuckRefundsJob < ApplicationJob
  retry_on PaymentGateway::Unavailable, wait: :polynomially_longer, attempts: 5

  def perform
    counts = stuck_orders.map { finish(_1) }.tally
    logger.info "FinishStuckRefundsJob refunded=#{counts[:refunded].to_i} failed=#{counts[:failed].to_i} " \
      "unavailable=#{counts[:unavailable].to_i}"
    raise PaymentGateway::Unavailable if counts[:unavailable]
  end

  private

  def stuck_orders = Order.paid.where(refund_error: nil, refund_started_at: ..15.minutes.ago)

  def finish(order)
    RefundOrder.(order:)
    :refunded
  rescue RefundOrder::Failed
    :failed
  rescue PaymentGateway::Unavailable
    :unavailable
  end
end
