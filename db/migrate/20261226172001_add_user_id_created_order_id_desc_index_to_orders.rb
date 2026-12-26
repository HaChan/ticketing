class AddUserIdCreatedOrderIdDescIndexToOrders < ActiveRecord::Migration[8.1]
  def change
    add_index :orders, %i[user_id created_at id], name: "orders_user_created_id_desc",
      order: { created_at: :desc, id: :desc }
  end
end
