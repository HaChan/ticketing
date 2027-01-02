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

ActiveRecord::Schema[8.1].define(version: 2027_01_02_000000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "ai_requests", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "event_id"
    t.string "kind", null: false
    t.jsonb "input", null: false
    t.string "status", default: "pending", null: false
    t.jsonb "output"
    t.string "error"
    t.integer "input_tokens", default: 0, null: false
    t.integer "output_tokens", default: 0, null: false
    t.bigint "cost_microusd", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["event_id"], name: "index_ai_requests_on_event_id"
    t.index ["user_id"], name: "index_ai_requests_on_user_id"
    t.check_constraint "kind::text = ANY (ARRAY['sales_summary'::character varying, 'order_question'::character varying]::text[])", name: "ai_requests_kind_check"
    t.check_constraint "status::text = ANY (ARRAY['pending'::character varying, 'done'::character varying, 'failed'::character varying]::text[])", name: "ai_requests_status_check"
  end

  create_table "events", force: :cascade do |t|
    t.string "name", null: false
    t.integer "tickets_remaining", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "organizer_id", null: false
    t.text "description", null: false
    t.string "venue", null: false
    t.datetime "starts_at", null: false
    t.string "time_zone", null: false
    t.bigint "price_cents", null: false
    t.integer "capacity", null: false
    t.string "status", default: "draft", null: false
    t.index ["organizer_id", "created_at", "id"], name: "events_organizer_created_id_desc", order: { created_at: :desc, id: :desc }
    t.index ["organizer_id"], name: "index_events_on_organizer_id"
    t.index ["status", "starts_at", "id"], name: "index_events_on_status_and_starts_at_and_id"
    t.check_constraint "capacity >= 1", name: "events_capacity_positive"
    t.check_constraint "price_cents >= 0", name: "events_price_cents_non_negative"
    t.check_constraint "status::text = ANY (ARRAY['draft'::character varying, 'published'::character varying, 'cancelled'::character varying]::text[])", name: "events_status_check"
    t.check_constraint "tickets_remaining >= 0 AND tickets_remaining <= capacity", name: "events_tickets_remaining_within_capacity"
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
    t.integer "quantity", default: 1, null: false
    t.datetime "expires_at"
    t.datetime "paid_at"
    t.string "payment_ref"
    t.datetime "cancelled_at"
    t.datetime "refunded_at"
    t.datetime "refund_started_at"
    t.string "refund_error"
    t.index ["event_id", "created_at"], name: "index_orders_on_event_id_and_created_at"
    t.index ["event_id", "created_at"], name: "orders_paid_event_created_cov", where: "((status)::text = 'paid'::text)", include: ["amount_cents"]
    t.index ["user_id", "created_at", "id"], name: "orders_user_created_id_desc", order: { created_at: :desc, id: :desc }
    t.check_constraint "amount_cents >= 0", name: "orders_amount_cents_non_negative"
    t.check_constraint "quantity >= 1 AND quantity <= 10", name: "orders_quantity_range"
    t.check_constraint "status::text = ANY (ARRAY['pending'::character varying, 'paid'::character varying, 'refunded'::character varying, 'cancelled'::character varying, 'expired'::character varying]::text[])", name: "orders_status_check"
  end

  create_table "orphaned_payments", force: :cascade do |t|
    t.bigint "order_id", null: false
    t.string "payment_ref", null: false
    t.datetime "refunded_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["order_id"], name: "index_orphaned_payments_on_order_id"
    t.index ["payment_ref"], name: "index_orphaned_payments_on_payment_ref", unique: true
  end

  create_table "sessions", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "token_digest", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["token_digest"], name: "index_sessions_on_token_digest", unique: true
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "email", null: false
    t.string "password_digest", null: false
    t.string "role", null: false
    t.string "time_zone", default: "UTC", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_users_on_email", unique: true
    t.check_constraint "email::text = lower(email::text)", name: "users_email_lowercase"
    t.check_constraint "role::text = ANY (ARRAY['buyer'::character varying, 'organizer'::character varying]::text[])", name: "users_role_check"
  end

  add_foreign_key "ai_requests", "events"
  add_foreign_key "ai_requests", "users"
  add_foreign_key "events", "users", column: "organizer_id"
  add_foreign_key "order_keys", "orders"
  add_foreign_key "orders", "events"
  add_foreign_key "orphaned_payments", "orders"
  add_foreign_key "sessions", "users"
end
