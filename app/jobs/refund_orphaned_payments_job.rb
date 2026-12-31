class RefundOrphanedPaymentsJob < ApplicationJob
  retry_on PaymentGateway::Unavailable, wait: :polynomially_longer, attempts: 5

  def perform
    logger.info "RefundOrphanedPaymentsJob refunded=#{RefundOrphanedPayments.()}"
  end
end
