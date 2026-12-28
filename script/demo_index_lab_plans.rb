def last_sql
  sqls = []
  sub = ActiveSupport::Notifications.subscribe("sql.active_record") { |*, p| sqls << p[:sql] }
  ActiveRecord::Base.uncached { yield }
  sqls.last
ensure
  ActiveSupport::Notifications.unsubscribe(sub)
end

def plan(title)
  sql = last_sql { yield }
  lines = ActiveRecord::Base.uncached do
    ActiveRecord::Base.connection.select_values("EXPLAIN (ANALYZE, BUFFERS) #{sql}")
  end
  puts "", "-- #{title}"
  puts lines.grep(/Buffers/).first.strip
  puts lines.grep(/Scan|Heap Fetches|Sort Method|Execution Time/).map(&:strip)
end

deep = Order.page_by_offset(1, page: 1000).last
cursor = [deep.created_at, deep.id]

plan("Sales report, event 1") { Order.daily_revenue(1) }
plan("Sales report, event 1, Asia/Ho_Chi_Minh") { Order.daily_revenue(1, time_zone: ActiveSupport::TimeZone["Asia/Ho_Chi_Minh"]) }
plan("User 1 orders, first page (cursor)") { Order.page_after(1, per: 11).to_a }
plan("User 1 orders after row 10,000 (cursor)") { Order.page_after(1, cursor:, per: 11).to_a }
plan("User 1 orders, page 1001 by OFFSET, for comparison") { Order.page_by_offset(1, page: 1001).to_a }
