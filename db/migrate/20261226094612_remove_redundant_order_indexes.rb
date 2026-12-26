class RemoveRedundantOrderIndexes < ActiveRecord::Migration[8.1]
  def change
    remove_index :orders, :event_id, name: "index_orders_on_event_id"
    remove_index :orders, %i[event_id created_at], name: "orders_paid_event_created",
      where: "status = 'paid'"
  end
end
