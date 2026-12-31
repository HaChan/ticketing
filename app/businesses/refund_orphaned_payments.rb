class RefundOrphanedPayments
  class << self
    # ponytail: claim before the gateway call gives at-most-once; a crash between claim and refund
    # leaves the orphan marked refunded without a refund. Add a refund_started_at state with a real gateway.
    def call
      OrphanedPayment.where(refunded_at: nil).joins(:order)
        .where("orders.payment_ref IS DISTINCT FROM orphaned_payments.payment_ref")
        .find_each.count do |orphan|
        next false unless orphan.claim_refund

        begin
          PaymentGateway.client.refund(orphan.payment_ref)
        rescue StandardError
          orphan.update_columns(refunded_at: nil)
          raise
        end
        true
      end
    end
  end
end
