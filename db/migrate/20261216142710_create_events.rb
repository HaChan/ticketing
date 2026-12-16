class CreateEvents < ActiveRecord::Migration[8.0]
  def change
    create_table :events do |t|
      t.string :name, null: false
      t.integer :tickets_remaining, null: false, default: 0

      t.timestamps
    end
    add_check_constraint :events, "tickets_remaining >= 0", name: "tickets_remaining_non_negative"
  end
end
