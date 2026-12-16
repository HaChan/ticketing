class CreateOrders < ActiveRecord::Migration[8.0]
  def change
    create_table :orders do |t|
      t.references :event, null: false, foreign_key: true
      t.bigint :user_id, null: false

      t.timestamps
    end
    add_index :orders, :user_id
  end
end
