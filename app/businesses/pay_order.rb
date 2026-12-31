class PayOrder
  class NotPayable < StandardError
  end

  class InvalidPaymentToken < StandardError
  end

  class << self
    def call(order:, payment_token:)
      return order if order.paid?
      raise NotPayable unless order.payable?
      raise InvalidPaymentToken unless payment_token.is_a?(String) && payment_token.present?

      ref = PaymentGateway.client.charge(token: payment_token, amount_cents: order.amount_cents)
      return order.reload if mark_paid(order, ref)

      record_orphan(order, ref, "lost race")
      raise NotPayable unless order.reload.paid?

      order
    end

    private

    def mark_paid(order, ref)
      order.mark_paid(ref)
    rescue StandardError
      record_orphan(order, ref, "mark_paid raised")
      raise
    end

    def record_orphan(order, ref, reason)
      Rails.logger.warn "PayOrder #{reason} order_id=#{order.id} payment_ref=#{ref}"
      OrphanedPayment.create!(order:, payment_ref: ref)
    end
  end
end
