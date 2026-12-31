require "test_helper"

class OrphanedPaymentTest < ActiveSupport::TestCase
  test "claim_refund on a stale copy claims only once" do
    orphan = create(:orphaned_payment)
    a = OrphanedPayment.find(orphan.id)
    b = OrphanedPayment.find(orphan.id)

    assert_equal true, a.claim_refund
    assert_equal false, b.claim_refund
    assert_not_nil orphan.reload.refunded_at
  end
end
