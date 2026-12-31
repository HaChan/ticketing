class CreateOrphanedPayments < ActiveRecord::Migration[8.1]
  def change
    create_table :orphaned_payments do |t|
      t.references :order, null: false, foreign_key: true
      t.string :payment_ref, null: false, index: { unique: true }
      t.datetime :refunded_at
      t.timestamps
    end
  end
end
