class CreateAiRequests < ActiveRecord::Migration[8.1]
  def change
    create_table :ai_requests do |t|
      t.references :user, null: false, foreign_key: true
      t.references :event, foreign_key: true
      t.string :kind, null: false
      t.jsonb :input, null: false
      t.string :status, null: false, default: "pending"
      t.jsonb :output
      t.string :error
      t.integer :input_tokens, null: false, default: 0
      t.integer :output_tokens, null: false, default: 0
      t.bigint :cost_microusd, null: false, default: 0
      t.timestamps

      t.check_constraint "kind IN ('sales_summary', 'order_question')", name: "ai_requests_kind_check"
      t.check_constraint "status IN ('pending', 'done', 'failed')", name: "ai_requests_status_check"
    end
  end
end
