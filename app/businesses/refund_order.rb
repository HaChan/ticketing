class RefundOrder
  class NotRefundable < StandardError
  end

  class Failed < StandardError
  end

  class << self
    def call(order:)
      return order if order.refunded?
      raise Failed if order.refund_error
      raise NotRefundable unless order.refundable?

      order.start_refund
      refund(order)
      order.mark_refunded
      raise NotRefundable unless order.reload.refunded?

      order
    end

    private

    def refund(order)
      PaymentGateway.client.refund(order.payment_ref)
    rescue PaymentGateway::Declined => e
      order.fail_refund(e.message)
      Rails.logger.error "RefundOrder failed order_id=#{order.id} reason=#{e.message}"
      raise Failed
    end
  end
end
