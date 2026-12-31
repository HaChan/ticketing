class AddPendingExpiresAtIndexToOrders < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :orders, :expires_at, where: "status = 'pending'", name: "orders_pending_expires_at",
      algorithm: :concurrently
  end
end
