class AddEventIdAndCreatedAtIndexToOrders < ActiveRecord::Migration[8.1]
  def change
    add_index :orders, %i[event_id created_at]
  end
end
