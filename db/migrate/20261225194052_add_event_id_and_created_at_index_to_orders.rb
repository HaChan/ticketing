class AddEventIdAndCreatedAtIndexToOrders < ActiveRecord::Migration[8.1]
  def change
    add_index :orders, [:event_id, :created_at]
  end
end
