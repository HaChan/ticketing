def runs(title, ruby, rel)
  puts "#### #{title}", "", "```ruby", ruby, "```", "", "```"
  sql = rel.to_sql
  puts "EXPLAIN (ANALYZE, BUFFERS) #{sql}"
  3.times do |i|
    out = ActiveRecord::Base.uncached { ActiveRecord::Base.connection.select_values("EXPLAIN (ANALYZE, BUFFERS) #{sql}").join("\n") }
    puts "", "-- Run #{i + 1}", out.rstrip
  end
  puts "```", ""
end

last = Order.page_by_offset(1, page: 1000).last
cur = [last.created_at, last.id]
cold = 100_000
cold_n = Order.where(user_id: cold).count
hot_n = Order.where(user_id: 1).count

puts "### Hot user 1 (#{hot_n} orders)", ""
runs "Offset, page 1", "Order.page_by_offset(1, page: 1)", Order.page_by_offset(1, page: 1)
runs "Offset, page 1000 (OFFSET 9990)", "Order.page_by_offset(1, page: 1000)", Order.page_by_offset(1, page: 1000)
runs "Cursor, first page", "Order.page_after(1)", Order.page_after(1)
runs "Cursor after position 10,000 (same rows as offset page 1001)",
  "last = Order.page_by_offset(1, page: 1000).last\nOrder.page_after(1, cursor: [last.created_at, last.id])",
  Order.page_after(1, cursor: cur)
puts "### Cold user #{cold} (#{cold_n} orders)", ""
runs "Offset, page 1", "Order.page_by_offset(#{cold}, page: 1)", Order.page_by_offset(cold, page: 1)
runs "Cursor, first page", "Order.page_after(#{cold})", Order.page_after(cold)
