class AddStatusAndAmountCentsToOrders < ActiveRecord::Migration[8.1]
  def change
    add_column :orders, :status, :string, null: false, default: "pending"
    add_column :orders, :amount_cents, :bigint, null: false, default: 0
    add_check_constraint :orders, "status IN ('pending', 'paid', 'refunded')",
      name: "orders_status_check"
    add_check_constraint :orders, "amount_cents >= 0", name: "orders_amount_cents_non_negative"
  end
end
