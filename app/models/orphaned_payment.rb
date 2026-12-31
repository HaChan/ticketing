class OrphanedPayment < ApplicationRecord
  belongs_to :order

  def claim_refund
    now = Time.current
    OrphanedPayment.where(id:, refunded_at: nil).update_all(refunded_at: now, updated_at: now) == 1
  end
end
