namespace :lab do
  desc "Index lab: wipe events/orders and seed 1,000 events + 1M skewed orders (development only)"
  task seed: :environment do
    abort "lab:seed only runs in development" unless Rails.env.development?

    conn = ActiveRecord::Base.connection
    started = Time.now

    conn.execute("TRUNCATE order_keys, orders, events RESTART IDENTITY CASCADE")

    organizer = User.find_or_create_by!(email: "lab-organizer@example.com") do |user|
      user.role = "organizer"
      user.password = SecureRandom.hex(16)
    end

    conn.execute(<<~SQL)
      INSERT INTO events (name, organizer_id, description, venue, starts_at, time_zone, price_cents,
                          capacity, tickets_remaining, status, created_at, updated_at)
      SELECT 'Event ' || i, #{organizer.id}, '', 'Lab venue', now() + interval '1 year', 'UTC',
             (i % 20 + 1) * 500, 1000000, 1000000, 'published', now(), now()
      FROM generate_series(1, 1000) AS i
    SQL

    # Skew: power(random(), 3) piles values near 0, so low ids are "hot".
    #   event 1 gets ~10% of all orders (~100k); event 1000 gets ~0.03% (~300).
    #   user 1 gets ~2% (~21k orders); most of the 100k users get a handful.
    # Status: 90% paid, 7% pending, 3% refunded. Price is fixed per event.
    # Times: spread over the last 365 days.
    conn.execute(<<~SQL)
      INSERT INTO orders (event_id, user_id, status, amount_cents, created_at, updated_at)
      SELECT event_id, user_id,
             CASE WHEN r < 0.90 THEN 'paid' WHEN r < 0.97 THEN 'pending' ELSE 'refunded' END,
             (event_id % 20 + 1) * 500,
             ts, ts
      FROM (
        SELECT floor(1000 * power(random(), 3))::int + 1   AS event_id,
               floor(100000 * power(random(), 3))::int + 1 AS user_id,
               random()                                     AS r,
               now() - random() * interval '365 days'       AS ts
        FROM generate_series(1, 1000000)
      ) AS s
    SQL

    conn.execute("ANALYZE events")
    conn.execute("ANALYZE orders")

    puts "Seeded in #{(Time.now - started).round(1)} s"
    puts "orders:    #{conn.select_value('SELECT count(*) FROM orders')}"
    puts "hot event  (id 1):    #{conn.select_value('SELECT count(*) FROM orders WHERE event_id = 1')} orders"
    puts "cold event (id 1000): #{conn.select_value('SELECT count(*) FROM orders WHERE event_id = 1000')} orders"
    puts "heavy user (id 1):    #{conn.select_value('SELECT count(*) FROM orders WHERE user_id = 1')} orders"
  end
end
