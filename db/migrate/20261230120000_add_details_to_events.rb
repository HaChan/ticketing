class AddDetailsToEvents < ActiveRecord::Migration[8.1]
  def change
    add_reference :events, :organizer, foreign_key: { to_table: :users }
    add_column :events, :description, :text
    add_column :events, :venue, :string
    add_column :events, :starts_at, :datetime
    add_column :events, :time_zone, :string
    add_column :events, :price_cents, :bigint
    add_column :events, :capacity, :integer
    add_column :events, :status, :string, default: "draft"

    reversible { |direction| direction.up { backfill_old_events } }

    %i[organizer_id description venue starts_at time_zone price_cents capacity status].each do |column|
      change_column_null :events, column, false
    end

    add_check_constraint :events, "price_cents >= 0", name: "events_price_cents_non_negative"
    add_check_constraint :events, "capacity >= 1", name: "events_capacity_positive"
    add_check_constraint :events, "status IN ('draft', 'published', 'cancelled')", name: "events_status_check"
    add_check_constraint :events, "tickets_remaining BETWEEN 0 AND capacity", name: "events_tickets_remaining_within_capacity"
  end

  private

  def backfill_old_events
    return unless select_value("SELECT 1 FROM events LIMIT 1")

    # Nobody knows this password, so the placeholder organizer can't log in.
    digest = quote(BCrypt::Password.create(SecureRandom.base58(24)))
    execute <<~SQL
      INSERT INTO users (email, password_digest, role, created_at, updated_at)
      VALUES ('legacy-organizer@example.invalid', #{digest}, 'organizer', now(), now())
      ON CONFLICT (email) DO NOTHING
    SQL
    execute <<~SQL
      UPDATE events SET
        organizer_id = (SELECT id FROM users WHERE email = 'legacy-organizer@example.invalid'),
        description = '', venue = '', starts_at = '2100-01-01 00:00:00', time_zone = 'UTC',
        price_cents = 0, capacity = GREATEST(tickets_remaining, 1)
    SQL
  end
end
