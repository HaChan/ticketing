class AddPaymentToOrders < ActiveRecord::Migration[8.1]
  def change
    add_column :orders, :paid_at, :datetime
    add_column :orders, :payment_ref, :string
    remove_check_constraint :orders, "status IN ('pending', 'paid', 'refunded', 'cancelled')", name: "orders_status_check"
    add_check_constraint :orders, "status IN ('pending', 'paid', 'refunded', 'cancelled', 'expired')",
      name: "orders_status_check"
  end
end
