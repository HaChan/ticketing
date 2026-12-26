class RemoveRedundantUserIdIndexFromOrders < ActiveRecord::Migration[8.1]
  def change
    remove_index :orders, :user_id, name: "index_orders_on_user_id"
  end
end
