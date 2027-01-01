class AddRefundColumnsToOrders < ActiveRecord::Migration[8.1]
  def change
    add_column :orders, :refunded_at, :datetime
    add_column :orders, :refund_started_at, :datetime
    add_column :orders, :refund_error, :string
  end
end
