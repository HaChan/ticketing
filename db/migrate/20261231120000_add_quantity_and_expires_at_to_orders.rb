class AddQuantityAndExpiresAtToOrders < ActiveRecord::Migration[8.1]
  def change
    add_column :orders, :quantity, :integer, null: false, default: 1
    add_check_constraint :orders, "quantity BETWEEN 1 AND 10", name: "orders_quantity_range"
    add_column :orders, :expires_at, :datetime
  end
end
