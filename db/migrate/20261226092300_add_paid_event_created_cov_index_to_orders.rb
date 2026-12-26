class AddPaidEventCreatedCovIndexToOrders < ActiveRecord::Migration[8.1]
  def change
    add_index :orders, %i[event_id created_at], name: "orders_paid_event_created_cov",
      include: %i[amount_cents],
      where: "status = 'paid'"
  end
end
