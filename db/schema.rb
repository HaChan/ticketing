# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_26_092300) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "events", force: :cascade do |t|
    t.string "name", null: false
    t.integer "tickets_remaining", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.check_constraint "tickets_remaining >= 0", name: "tickets_remaining_non_negative"
  end

  create_table "order_keys", force: :cascade do |t|
    t.string "key"
    t.integer "user_id", null: false
    t.bigint "order_id"
    t.jsonb "order_params"
    t.integer "response_status"
    t.jsonb "response_body"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["order_id"], name: "index_order_keys_on_order_id"
    t.index ["user_id", "key"], name: "index_order_keys_on_user_id_and_key", unique: true
  end

  create_table "orders", force: :cascade do |t|
    t.bigint "event_id", null: false
    t.bigint "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "status", default: "pending", null: false
    t.bigint "amount_cents", default: 0, null: false
    t.index ["event_id", "created_at"], name: "index_orders_on_event_id_and_created_at"
    t.index ["event_id", "created_at"], name: "orders_paid_event_created", where: "((status)::text = 'paid'::text)"
    t.index ["event_id", "created_at"], name: "orders_paid_event_created_cov", where: "((status)::text = 'paid'::text)", include: ["amount_cents"]
    t.index ["event_id"], name: "index_orders_on_event_id"
    t.index ["user_id"], name: "index_orders_on_user_id"
    t.check_constraint "amount_cents >= 0", name: "orders_amount_cents_non_negative"
    t.check_constraint "status::text = ANY (ARRAY['pending'::character varying, 'paid'::character varying, 'refunded'::character varying]::text[])", name: "orders_status_check"
  end

  add_foreign_key "order_keys", "orders"
  add_foreign_key "orders", "events"
end
