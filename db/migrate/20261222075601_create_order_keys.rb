class CreateOrderKeys < ActiveRecord::Migration[8.0]
  def change
    create_table :order_keys do |t|
      t.string :key
      t.integer :user_id, null: false
      t.references :order, foreign_key: true
      t.jsonb :order_params
      t.integer :response_status
      t.jsonb :response_body
      t.index %i[user_id key], unique: true

      t.timestamps
    end
  end
end
