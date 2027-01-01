module PaymentGateway
  class Declined < StandardError
  end

  class Unavailable < StandardError
  end

  # Adapter contract for refund(payment_ref): it refunds the whole charge at most once per payment_ref.
  # A repeated or concurrent call for the same ref succeeds without moving money again (a real adapter
  # sends the ref as the idempotency key). Declined is permanent; Unavailable is transient, and the
  # refund may or may not have happened. RefundOrder's marker, FinishStuckRefundsJob and concurrent
  # refunds are safe only because of this.
  class << self
    # ponytail: Fake is the only gateway; read config here when a real one lands
    def client = Fake
  end
end
