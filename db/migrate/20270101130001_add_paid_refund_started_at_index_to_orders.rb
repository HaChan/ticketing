class AddPaidRefundStartedAtIndexToOrders < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :orders, :refund_started_at, where: "status = 'paid' AND refund_started_at IS NOT NULL",
      name: "orders_paid_refund_started_at", algorithm: :concurrently
  end
end
