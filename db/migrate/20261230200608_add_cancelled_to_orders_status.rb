class AddCancelledToOrdersStatus < ActiveRecord::Migration[8.1]
  def change
    remove_check_constraint :orders, "status IN ('pending', 'paid', 'refunded')", name: "orders_status_check"
    add_check_constraint :orders, "status IN ('pending', 'paid', 'refunded', 'cancelled')", name: "orders_status_check"
  end
end
