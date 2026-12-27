# Raw runs: users orders, newest first

Raw `EXPLAIN` output for [Index lab: users orders, newest first](../index-lab.md#pagination-comparison). The medians are in the summary.

## Base Line
Only `index_orders_on_user_id`.

### Hot user 1 (21,536 orders)

#### Offset, page 1

```ruby
Order.page_by_offset(1, page: 1)
```

```
EXPLAIN (ANALYZE, BUFFERS) SELECT "orders".* FROM "orders" WHERE "orders"."user_id" = 1 ORDER BY "orders"."created_at" DESC, "orders"."id" DESC LIMIT 10 OFFSET 0

-- Run 1
Limit  (cost=12534.94..12534.97 rows=10 width=53) (actual time=25.915..25.920 rows=10 loops=1)
  Buffers: shared hit=9708
  ->  Sort  (cost=12534.94..12588.86 rows=21567 width=53) (actual time=25.912..25.915 rows=10 loops=1)
        Sort Key: created_at DESC, id DESC
        Sort Method: top-N heapsort  Memory: 27kB
        Buffers: shared hit=9708
        ->  Bitmap Heap Scan on orders  (cost=295.57..12068.89 rows=21567 width=53) (actual time=3.918..21.900 rows=21536 loops=1)
              Recheck Cond: (user_id = 1)
              Heap Blocks: exact=9689
              Buffers: shared hit=9708
              ->  Bitmap Index Scan on index_orders_on_user_id  (cost=0.00..290.18 rows=21567 width=0) (actual time=2.205..2.205 rows=21536 loops=1)
                    Index Cond: (user_id = 1)
                    Buffers: shared hit=19
Planning Time: 0.123 ms
Execution Time: 25.953 ms

-- Run 2
Limit  (cost=12534.94..12534.97 rows=10 width=53) (actual time=25.588..25.595 rows=10 loops=1)
  Buffers: shared hit=9708
  ->  Sort  (cost=12534.94..12588.86 rows=21567 width=53) (actual time=25.585..25.590 rows=10 loops=1)
        Sort Key: created_at DESC, id DESC
        Sort Method: top-N heapsort  Memory: 27kB
        Buffers: shared hit=9708
        ->  Bitmap Heap Scan on orders  (cost=295.57..12068.89 rows=21567 width=53) (actual time=2.991..21.575 rows=21536 loops=1)
              Recheck Cond: (user_id = 1)
              Heap Blocks: exact=9689
              Buffers: shared hit=9708
              ->  Bitmap Index Scan on index_orders_on_user_id  (cost=0.00..290.18 rows=21567 width=0) (actual time=1.512..1.512 rows=21536 loops=1)
                    Index Cond: (user_id = 1)
                    Buffers: shared hit=19
Planning Time: 0.173 ms
Execution Time: 25.644 ms

-- Run 3
Limit  (cost=12534.94..12534.97 rows=10 width=53) (actual time=29.412..29.416 rows=10 loops=1)
  Buffers: shared hit=9708
  ->  Sort  (cost=12534.94..12588.86 rows=21567 width=53) (actual time=29.407..29.409 rows=10 loops=1)
        Sort Key: created_at DESC, id DESC
        Sort Method: top-N heapsort  Memory: 27kB
        Buffers: shared hit=9708
        ->  Bitmap Heap Scan on orders  (cost=295.57..12068.89 rows=21567 width=53) (actual time=4.071..24.777 rows=21536 loops=1)
              Recheck Cond: (user_id = 1)
              Heap Blocks: exact=9689
              Buffers: shared hit=9708
              ->  Bitmap Index Scan on index_orders_on_user_id  (cost=0.00..290.18 rows=21567 width=0) (actual time=2.266..2.266 rows=21536 loops=1)
                    Index Cond: (user_id = 1)
                    Buffers: shared hit=19
Planning Time: 0.364 ms
Execution Time: 29.552 ms
```

#### Offset, page 1000 (OFFSET 9990)

```ruby
Order.page_by_offset(1, page: 1000)
```

```
EXPLAIN (ANALYZE, BUFFERS) SELECT "orders".* FROM "orders" WHERE "orders"."user_id" = 1 ORDER BY "orders"."created_at" DESC, "orders"."id" DESC LIMIT 10 OFFSET 9990

-- Run 1
Limit  (cost=13634.58..13634.60 rows=10 width=53) (actual time=34.720..34.725 rows=10 loops=1)
  Buffers: shared hit=9708
  ->  Sort  (cost=13609.60..13663.52 rows=21567 width=53) (actual time=32.661..34.338 rows=10000 loops=1)
        Sort Key: created_at DESC, id DESC
        Sort Method: top-N heapsort  Memory: 2875kB
        Buffers: shared hit=9708
        ->  Bitmap Heap Scan on orders  (cost=295.57..12068.89 rows=21567 width=53) (actual time=2.945..21.207 rows=21536 loops=1)
              Recheck Cond: (user_id = 1)
              Heap Blocks: exact=9689
              Buffers: shared hit=9708
              ->  Bitmap Index Scan on index_orders_on_user_id  (cost=0.00..290.18 rows=21567 width=0) (actual time=1.482..1.483 rows=21536 loops=1)
                    Index Cond: (user_id = 1)
                    Buffers: shared hit=19
Planning Time: 0.183 ms
Execution Time: 35.221 ms

-- Run 2
Limit  (cost=13634.58..13634.60 rows=10 width=53) (actual time=42.791..42.797 rows=10 loops=1)
  Buffers: shared hit=9708
  ->  Sort  (cost=13609.60..13663.52 rows=21567 width=53) (actual time=39.276..42.307 rows=10000 loops=1)
        Sort Key: created_at DESC, id DESC
        Sort Method: top-N heapsort  Memory: 2875kB
        Buffers: shared hit=9708
        ->  Bitmap Heap Scan on orders  (cost=295.57..12068.89 rows=21567 width=53) (actual time=3.758..25.894 rows=21536 loops=1)
              Recheck Cond: (user_id = 1)
              Heap Blocks: exact=9689
              Buffers: shared hit=9708
              ->  Bitmap Index Scan on index_orders_on_user_id  (cost=0.00..290.18 rows=21567 width=0) (actual time=2.287..2.288 rows=21536 loops=1)
                    Index Cond: (user_id = 1)
                    Buffers: shared hit=19
Planning Time: 0.193 ms
Execution Time: 43.232 ms

-- Run 3
Limit  (cost=13634.58..13634.60 rows=10 width=53) (actual time=41.012..41.017 rows=10 loops=1)
  Buffers: shared hit=9708
  ->  Sort  (cost=13609.60..13663.52 rows=21567 width=53) (actual time=38.999..40.620 rows=10000 loops=1)
        Sort Key: created_at DESC, id DESC
        Sort Method: top-N heapsort  Memory: 2875kB
        Buffers: shared hit=9708
        ->  Bitmap Heap Scan on orders  (cost=295.57..12068.89 rows=21567 width=53) (actual time=3.369..25.747 rows=21536 loops=1)
              Recheck Cond: (user_id = 1)
              Heap Blocks: exact=9689
              Buffers: shared hit=9708
              ->  Bitmap Index Scan on index_orders_on_user_id  (cost=0.00..290.18 rows=21567 width=0) (actual time=1.690..1.691 rows=21536 loops=1)
                    Index Cond: (user_id = 1)
                    Buffers: shared hit=19
Planning Time: 0.122 ms
Execution Time: 41.480 ms
```

#### Cursor, first page

```ruby
Order.page_after(1)
```

```
EXPLAIN (ANALYZE, BUFFERS) SELECT "orders".* FROM "orders" WHERE "orders"."user_id" = 1 ORDER BY "orders"."created_at" DESC, "orders"."id" DESC LIMIT 10

-- Run 1
Limit  (cost=12534.94..12534.97 rows=10 width=53) (actual time=29.789..29.793 rows=10 loops=1)
  Buffers: shared hit=9708
  ->  Sort  (cost=12534.94..12588.86 rows=21567 width=53) (actual time=29.787..29.789 rows=10 loops=1)
        Sort Key: created_at DESC, id DESC
        Sort Method: top-N heapsort  Memory: 27kB
        Buffers: shared hit=9708
        ->  Bitmap Heap Scan on orders  (cost=295.57..12068.89 rows=21567 width=53) (actual time=3.137..25.466 rows=21536 loops=1)
              Recheck Cond: (user_id = 1)
              Heap Blocks: exact=9689
              Buffers: shared hit=9708
              ->  Bitmap Index Scan on index_orders_on_user_id  (cost=0.00..290.18 rows=21567 width=0) (actual time=1.280..1.281 rows=21536 loops=1)
                    Index Cond: (user_id = 1)
                    Buffers: shared hit=19
Planning Time: 0.105 ms
Execution Time: 29.824 ms

-- Run 2
Limit  (cost=12534.94..12534.97 rows=10 width=53) (actual time=29.165..29.169 rows=10 loops=1)
  Buffers: shared hit=9708
  ->  Sort  (cost=12534.94..12588.86 rows=21567 width=53) (actual time=29.161..29.164 rows=10 loops=1)
        Sort Key: created_at DESC, id DESC
        Sort Method: top-N heapsort  Memory: 27kB
        Buffers: shared hit=9708
        ->  Bitmap Heap Scan on orders  (cost=295.57..12068.89 rows=21567 width=53) (actual time=2.973..24.625 rows=21536 loops=1)
              Recheck Cond: (user_id = 1)
              Heap Blocks: exact=9689
              Buffers: shared hit=9708
              ->  Bitmap Index Scan on index_orders_on_user_id  (cost=0.00..290.18 rows=21567 width=0) (actual time=1.352..1.352 rows=21536 loops=1)
                    Index Cond: (user_id = 1)
                    Buffers: shared hit=19
Planning Time: 0.233 ms
Execution Time: 29.216 ms

-- Run 3
Limit  (cost=12534.94..12534.97 rows=10 width=53) (actual time=30.130..30.136 rows=10 loops=1)
  Buffers: shared hit=9708
  ->  Sort  (cost=12534.94..12588.86 rows=21567 width=53) (actual time=30.128..30.131 rows=10 loops=1)
        Sort Key: created_at DESC, id DESC
        Sort Method: top-N heapsort  Memory: 27kB
        Buffers: shared hit=9708
        ->  Bitmap Heap Scan on orders  (cost=295.57..12068.89 rows=21567 width=53) (actual time=3.487..25.725 rows=21536 loops=1)
              Recheck Cond: (user_id = 1)
              Heap Blocks: exact=9689
              Buffers: shared hit=9708
              ->  Bitmap Index Scan on index_orders_on_user_id  (cost=0.00..290.18 rows=21567 width=0) (actual time=1.486..1.487 rows=21536 loops=1)
                    Index Cond: (user_id = 1)
                    Buffers: shared hit=19
Planning Time: 0.146 ms
Execution Time: 30.172 ms
```

#### Cursor after position 10,000 (same rows as offset page 1001)

```ruby
last = Order.page_by_offset(1, page: 1000).last
Order.page_after(1, cursor: [last.created_at, last.id])
```

```
EXPLAIN (ANALYZE, BUFFERS) SELECT "orders".* FROM "orders" WHERE "orders"."user_id" = 1 AND ((created_at, id) < ('2026-07-06 23:26:20.617696', 126799)) ORDER BY "orders"."created_at" DESC, "orders"."id" DESC LIMIT 10

-- Run 1
Limit  (cost=12419.30..12419.33 rows=10 width=53) (actual time=26.767..26.772 rows=10 loops=1)
  Buffers: shared hit=9708
  ->  Sort  (cost=12419.30..12447.66 rows=11344 width=53) (actual time=26.765..26.767 rows=10 loops=1)
        Sort Key: created_at DESC, id DESC
        Sort Method: top-N heapsort  Memory: 27kB
        Buffers: shared hit=9708
        ->  Bitmap Heap Scan on orders  (cost=293.01..12174.17 rows=11344 width=53) (actual time=3.524..24.482 rows=11536 loops=1)
              Recheck Cond: (user_id = 1)
              Filter: (ROW(created_at, id) < ROW('2026-07-06 23:26:20.617696'::timestamp without time zone, 126799))
              Rows Removed by Filter: 10000
              Heap Blocks: exact=9689
              Buffers: shared hit=9708
              ->  Bitmap Index Scan on index_orders_on_user_id  (cost=0.00..290.18 rows=21567 width=0) (actual time=1.654..1.655 rows=21536 loops=1)
                    Index Cond: (user_id = 1)
                    Buffers: shared hit=19
Planning:
  Buffers: shared hit=9
Planning Time: 0.161 ms
Execution Time: 26.812 ms

-- Run 2
Limit  (cost=12419.30..12419.33 rows=10 width=53) (actual time=25.643..25.649 rows=10 loops=1)
  Buffers: shared hit=9708
  ->  Sort  (cost=12419.30..12447.66 rows=11344 width=53) (actual time=25.641..25.644 rows=10 loops=1)
        Sort Key: created_at DESC, id DESC
        Sort Method: top-N heapsort  Memory: 27kB
        Buffers: shared hit=9708
        ->  Bitmap Heap Scan on orders  (cost=293.01..12174.17 rows=11344 width=53) (actual time=2.995..23.296 rows=11536 loops=1)
              Recheck Cond: (user_id = 1)
              Filter: (ROW(created_at, id) < ROW('2026-07-06 23:26:20.617696'::timestamp without time zone, 126799))
              Rows Removed by Filter: 10000
              Heap Blocks: exact=9689
              Buffers: shared hit=9708
              ->  Bitmap Index Scan on index_orders_on_user_id  (cost=0.00..290.18 rows=21567 width=0) (actual time=1.413..1.414 rows=21536 loops=1)
                    Index Cond: (user_id = 1)
                    Buffers: shared hit=19
Planning Time: 0.178 ms
Execution Time: 25.682 ms

-- Run 3
Limit  (cost=12419.30..12419.33 rows=10 width=53) (actual time=27.987..27.993 rows=10 loops=1)
  Buffers: shared hit=9708
  ->  Sort  (cost=12419.30..12447.66 rows=11344 width=53) (actual time=27.984..27.987 rows=10 loops=1)
        Sort Key: created_at DESC, id DESC
        Sort Method: top-N heapsort  Memory: 27kB
        Buffers: shared hit=9708
        ->  Bitmap Heap Scan on orders  (cost=293.01..12174.17 rows=11344 width=53) (actual time=3.440..25.558 rows=11536 loops=1)
              Recheck Cond: (user_id = 1)
              Filter: (ROW(created_at, id) < ROW('2026-07-06 23:26:20.617696'::timestamp without time zone, 126799))
              Rows Removed by Filter: 10000
              Heap Blocks: exact=9689
              Buffers: shared hit=9708
              ->  Bitmap Index Scan on index_orders_on_user_id  (cost=0.00..290.18 rows=21567 width=0) (actual time=1.895..1.896 rows=21536 loops=1)
                    Index Cond: (user_id = 1)
                    Buffers: shared hit=19
Planning Time: 0.439 ms
Execution Time: 28.059 ms
```

### Cold user 100000 (4 orders)

#### Offset, page 1

```ruby
Order.page_by_offset(100000, page: 1)
```

```
EXPLAIN (ANALYZE, BUFFERS) SELECT "orders".* FROM "orders" WHERE "orders"."user_id" = 100000 ORDER BY "orders"."created_at" DESC, "orders"."id" DESC LIMIT 10 OFFSET 0

-- Run 1
Limit  (cost=86.60..86.62 rows=10 width=53) (actual time=0.047..0.048 rows=4 loops=1)
  Buffers: shared hit=7
  ->  Sort  (cost=86.60..86.65 rows=21 width=53) (actual time=0.045..0.046 rows=4 loops=1)
        Sort Key: created_at DESC, id DESC
        Sort Method: quicksort  Memory: 25kB
        Buffers: shared hit=7
        ->  Bitmap Heap Scan on orders  (cost=4.59..86.14 rows=21 width=53) (actual time=0.028..0.036 rows=4 loops=1)
              Recheck Cond: (user_id = 100000)
              Heap Blocks: exact=4
              Buffers: shared hit=7
              ->  Bitmap Index Scan on index_orders_on_user_id  (cost=0.00..4.58 rows=21 width=0) (actual time=0.020..0.020 rows=4 loops=1)
                    Index Cond: (user_id = 100000)
                    Buffers: shared hit=3
Planning Time: 0.117 ms
Execution Time: 0.071 ms

-- Run 2
Limit  (cost=86.60..86.62 rows=10 width=53) (actual time=0.043..0.044 rows=4 loops=1)
  Buffers: shared hit=7
  ->  Sort  (cost=86.60..86.65 rows=21 width=53) (actual time=0.041..0.042 rows=4 loops=1)
        Sort Key: created_at DESC, id DESC
        Sort Method: quicksort  Memory: 25kB
        Buffers: shared hit=7
        ->  Bitmap Heap Scan on orders  (cost=4.59..86.14 rows=21 width=53) (actual time=0.026..0.034 rows=4 loops=1)
              Recheck Cond: (user_id = 100000)
              Heap Blocks: exact=4
              Buffers: shared hit=7
              ->  Bitmap Index Scan on index_orders_on_user_id  (cost=0.00..4.58 rows=21 width=0) (actual time=0.018..0.019 rows=4 loops=1)
                    Index Cond: (user_id = 100000)
                    Buffers: shared hit=3
Planning Time: 0.102 ms
Execution Time: 0.064 ms

-- Run 3
Limit  (cost=86.60..86.62 rows=10 width=53) (actual time=0.043..0.044 rows=4 loops=1)
  Buffers: shared hit=7
  ->  Sort  (cost=86.60..86.65 rows=21 width=53) (actual time=0.042..0.043 rows=4 loops=1)
        Sort Key: created_at DESC, id DESC
        Sort Method: quicksort  Memory: 25kB
        Buffers: shared hit=7
        ->  Bitmap Heap Scan on orders  (cost=4.59..86.14 rows=21 width=53) (actual time=0.027..0.034 rows=4 loops=1)
              Recheck Cond: (user_id = 100000)
              Heap Blocks: exact=4
              Buffers: shared hit=7
              ->  Bitmap Index Scan on index_orders_on_user_id  (cost=0.00..4.58 rows=21 width=0) (actual time=0.019..0.019 rows=4 loops=1)
                    Index Cond: (user_id = 100000)
                    Buffers: shared hit=3
Planning Time: 0.109 ms
Execution Time: 0.066 ms
```

#### Cursor, first page

```ruby
Order.page_after(100000)
```

```
EXPLAIN (ANALYZE, BUFFERS) SELECT "orders".* FROM "orders" WHERE "orders"."user_id" = 100000 ORDER BY "orders"."created_at" DESC, "orders"."id" DESC LIMIT 10

-- Run 1
Limit  (cost=86.60..86.62 rows=10 width=53) (actual time=0.043..0.044 rows=4 loops=1)
  Buffers: shared hit=7
  ->  Sort  (cost=86.60..86.65 rows=21 width=53) (actual time=0.042..0.043 rows=4 loops=1)
        Sort Key: created_at DESC, id DESC
        Sort Method: quicksort  Memory: 25kB
        Buffers: shared hit=7
        ->  Bitmap Heap Scan on orders  (cost=4.59..86.14 rows=21 width=53) (actual time=0.027..0.034 rows=4 loops=1)
              Recheck Cond: (user_id = 100000)
              Heap Blocks: exact=4
              Buffers: shared hit=7
              ->  Bitmap Index Scan on index_orders_on_user_id  (cost=0.00..4.58 rows=21 width=0) (actual time=0.018..0.019 rows=4 loops=1)
                    Index Cond: (user_id = 100000)
                    Buffers: shared hit=3
Planning Time: 0.130 ms
Execution Time: 0.069 ms

-- Run 2
Limit  (cost=86.60..86.62 rows=10 width=53) (actual time=0.059..0.061 rows=4 loops=1)
  Buffers: shared hit=7
  ->  Sort  (cost=86.60..86.65 rows=21 width=53) (actual time=0.058..0.059 rows=4 loops=1)
        Sort Key: created_at DESC, id DESC
        Sort Method: quicksort  Memory: 25kB
        Buffers: shared hit=7
        ->  Bitmap Heap Scan on orders  (cost=4.59..86.14 rows=21 width=53) (actual time=0.039..0.047 rows=4 loops=1)
              Recheck Cond: (user_id = 100000)
              Heap Blocks: exact=4
              Buffers: shared hit=7
              ->  Bitmap Index Scan on index_orders_on_user_id  (cost=0.00..4.58 rows=21 width=0) (actual time=0.027..0.027 rows=4 loops=1)
                    Index Cond: (user_id = 100000)
                    Buffers: shared hit=3
Planning Time: 0.179 ms
Execution Time: 0.091 ms

-- Run 3
Limit  (cost=86.60..86.62 rows=10 width=53) (actual time=0.045..0.046 rows=4 loops=1)
  Buffers: shared hit=7
  ->  Sort  (cost=86.60..86.65 rows=21 width=53) (actual time=0.044..0.044 rows=4 loops=1)
        Sort Key: created_at DESC, id DESC
        Sort Method: quicksort  Memory: 25kB
        Buffers: shared hit=7
        ->  Bitmap Heap Scan on orders  (cost=4.59..86.14 rows=21 width=53) (actual time=0.029..0.036 rows=4 loops=1)
              Recheck Cond: (user_id = 100000)
              Heap Blocks: exact=4
              Buffers: shared hit=7
              ->  Bitmap Index Scan on index_orders_on_user_id  (cost=0.00..4.58 rows=21 width=0) (actual time=0.020..0.020 rows=4 loops=1)
                    Index Cond: (user_id = 100000)
                    Buffers: shared hit=3
Planning Time: 0.118 ms
Execution Time: 0.069 ms
```

## Added index (user_id, created_at DESC, id DESC)
`orders_user_created_id_desc`, measured 2026-12-27 after `VACUUM (INDEX_CLEANUP ON, ANALYZE) orders`.

### Hot user 1 (21536 orders)

#### Offset, page 1

```ruby
Order.page_by_offset(1, page: 1)
```

```
EXPLAIN (ANALYZE, BUFFERS) SELECT "orders".* FROM "orders" WHERE "orders"."user_id" = 1 ORDER BY "orders"."created_at" DESC, "orders"."id" DESC LIMIT 10 OFFSET 0

-- Run 1
Limit  (cost=0.42..20.09 rows=10 width=53) (actual time=0.392..0.408 rows=10 loops=1)
  Buffers: shared hit=11 read=2
  ->  Index Scan using orders_user_created_id_desc on orders  (cost=0.42..46336.46 rows=23567 width=53) (actual time=0.391..0.406 rows=10 loops=1)
        Index Cond: (user_id = 1)
        Buffers: shared hit=11 read=2
Planning Time: 0.107 ms
Execution Time: 0.424 ms

-- Run 2
Limit  (cost=0.42..20.09 rows=10 width=53) (actual time=0.022..0.035 rows=10 loops=1)
  Buffers: shared hit=13
  ->  Index Scan using orders_user_created_id_desc on orders  (cost=0.42..46336.46 rows=23567 width=53) (actual time=0.021..0.033 rows=10 loops=1)
        Index Cond: (user_id = 1)
        Buffers: shared hit=13
Planning Time: 0.094 ms
Execution Time: 0.048 ms

-- Run 3
Limit  (cost=0.42..20.09 rows=10 width=53) (actual time=0.024..0.040 rows=10 loops=1)
  Buffers: shared hit=13
  ->  Index Scan using orders_user_created_id_desc on orders  (cost=0.42..46336.46 rows=23567 width=53) (actual time=0.023..0.038 rows=10 loops=1)
        Index Cond: (user_id = 1)
        Buffers: shared hit=13
Planning Time: 0.094 ms
Execution Time: 0.053 ms
```

#### Offset, page 1000 (OFFSET 9990)

```ruby
Order.page_by_offset(1, page: 1000)
```

```
EXPLAIN (ANALYZE, BUFFERS) SELECT "orders".* FROM "orders" WHERE "orders"."user_id" = 1 ORDER BY "orders"."created_at" DESC, "orders"."id" DESC LIMIT 10 OFFSET 9990

-- Run 1
Limit  (cost=13690.22..13690.25 rows=10 width=53) (actual time=30.180..30.184 rows=10 loops=1)
  Buffers: shared hit=9708
  ->  Sort  (cost=13665.25..13724.17 rows=23567 width=53) (actual time=28.368..29.800 rows=10000 loops=1)
        Sort Key: created_at DESC, id DESC
        Sort Method: top-N heapsort  Memory: 2875kB
        Buffers: shared hit=9708
        ->  Bitmap Heap Scan on orders  (cost=323.07..11981.66 rows=23567 width=53) (actual time=3.068..17.841 rows=21536 loops=1)
              Recheck Cond: (user_id = 1)
              Heap Blocks: exact=9689
              Buffers: shared hit=9708
              ->  Bitmap Index Scan on index_orders_on_user_id  (cost=0.00..317.18 rows=23567 width=0) (actual time=1.599..1.600 rows=21536 loops=1)
                    Index Cond: (user_id = 1)
                    Buffers: shared hit=19
Planning Time: 0.098 ms
Execution Time: 30.572 ms

-- Run 2
Limit  (cost=13690.22..13690.25 rows=10 width=53) (actual time=29.156..29.160 rows=10 loops=1)
  Buffers: shared hit=9708
  ->  Sort  (cost=13665.25..13724.17 rows=23567 width=53) (actual time=27.299..28.777 rows=10000 loops=1)
        Sort Key: created_at DESC, id DESC
        Sort Method: top-N heapsort  Memory: 2875kB
        Buffers: shared hit=9708
        ->  Bitmap Heap Scan on orders  (cost=323.07..11981.66 rows=23567 width=53) (actual time=2.988..17.380 rows=21536 loops=1)
              Recheck Cond: (user_id = 1)
              Heap Blocks: exact=9689
              Buffers: shared hit=9708
              ->  Bitmap Index Scan on index_orders_on_user_id  (cost=0.00..317.18 rows=23567 width=0) (actual time=1.463..1.464 rows=21536 loops=1)
                    Index Cond: (user_id = 1)
                    Buffers: shared hit=19
Planning Time: 0.171 ms
Execution Time: 29.596 ms

-- Run 3
Limit  (cost=13690.22..13690.25 rows=10 width=53) (actual time=28.765..28.769 rows=10 loops=1)
  Buffers: shared hit=9708
  ->  Sort  (cost=13665.25..13724.17 rows=23567 width=53) (actual time=26.948..28.383 rows=10000 loops=1)
        Sort Key: created_at DESC, id DESC
        Sort Method: top-N heapsort  Memory: 2875kB
        Buffers: shared hit=9708
        ->  Bitmap Heap Scan on orders  (cost=323.07..11981.66 rows=23567 width=53) (actual time=3.185..17.224 rows=21536 loops=1)
              Recheck Cond: (user_id = 1)
              Heap Blocks: exact=9689
              Buffers: shared hit=9708
              ->  Bitmap Index Scan on index_orders_on_user_id  (cost=0.00..317.18 rows=23567 width=0) (actual time=1.274..1.275 rows=21536 loops=1)
                    Index Cond: (user_id = 1)
                    Buffers: shared hit=19
Planning Time: 0.102 ms
Execution Time: 29.165 ms
```

#### Cursor, first page

```ruby
Order.page_after(1)
```

```
EXPLAIN (ANALYZE, BUFFERS) SELECT "orders".* FROM "orders" WHERE "orders"."user_id" = 1 ORDER BY "orders"."created_at" DESC, "orders"."id" DESC LIMIT 10

-- Run 1
Limit  (cost=0.42..20.09 rows=10 width=53) (actual time=0.023..0.038 rows=10 loops=1)
  Buffers: shared hit=13
  ->  Index Scan using orders_user_created_id_desc on orders  (cost=0.42..46336.46 rows=23567 width=53) (actual time=0.022..0.036 rows=10 loops=1)
        Index Cond: (user_id = 1)
        Buffers: shared hit=13
Planning Time: 0.111 ms
Execution Time: 0.052 ms

-- Run 2
Limit  (cost=0.42..20.09 rows=10 width=53) (actual time=0.022..0.036 rows=10 loops=1)
  Buffers: shared hit=13
  ->  Index Scan using orders_user_created_id_desc on orders  (cost=0.42..46336.46 rows=23567 width=53) (actual time=0.021..0.035 rows=10 loops=1)
        Index Cond: (user_id = 1)
        Buffers: shared hit=13
Planning Time: 0.090 ms
Execution Time: 0.049 ms

-- Run 3
Limit  (cost=0.42..20.09 rows=10 width=53) (actual time=0.020..0.031 rows=10 loops=1)
  Buffers: shared hit=13
  ->  Index Scan using orders_user_created_id_desc on orders  (cost=0.42..46336.46 rows=23567 width=53) (actual time=0.020..0.030 rows=10 loops=1)
        Index Cond: (user_id = 1)
        Buffers: shared hit=13
Planning Time: 0.091 ms
Execution Time: 0.044 ms
```

#### Cursor after position 10,000 (same rows as offset page 1001)

```ruby
last = Order.page_by_offset(1, page: 1000).last
Order.page_after(1, cursor: [last.created_at, last.id])
```

```
EXPLAIN (ANALYZE, BUFFERS) SELECT "orders".* FROM "orders" WHERE "orders"."user_id" = 1 AND ((created_at, id) < ('2026-07-06 23:26:20.617696', 126799)) ORDER BY "orders"."created_at" DESC, "orders"."id" DESC LIMIT 10

-- Run 1
Limit  (cost=0.42..26.75 rows=10 width=53) (actual time=0.161..0.175 rows=10 loops=1)
  Buffers: shared hit=12 read=1
  ->  Index Scan using orders_user_created_id_desc on orders  (cost=0.42..32486.93 rows=12339 width=53) (actual time=0.160..0.173 rows=10 loops=1)
        Index Cond: ((user_id = 1) AND (ROW(created_at, id) < ROW('2026-07-06 23:26:20.617696'::timestamp without time zone, 126799)))
        Buffers: shared hit=12 read=1
Planning:
  Buffers: shared hit=9
Planning Time: 0.127 ms
Execution Time: 0.195 ms

-- Run 2
Limit  (cost=0.42..26.75 rows=10 width=53) (actual time=0.023..0.037 rows=10 loops=1)
  Buffers: shared hit=13
  ->  Index Scan using orders_user_created_id_desc on orders  (cost=0.42..32486.93 rows=12339 width=53) (actual time=0.022..0.035 rows=10 loops=1)
        Index Cond: ((user_id = 1) AND (ROW(created_at, id) < ROW('2026-07-06 23:26:20.617696'::timestamp without time zone, 126799)))
        Buffers: shared hit=13
Planning Time: 0.107 ms
Execution Time: 0.052 ms

-- Run 3
Limit  (cost=0.42..26.75 rows=10 width=53) (actual time=0.023..0.037 rows=10 loops=1)
  Buffers: shared hit=13
  ->  Index Scan using orders_user_created_id_desc on orders  (cost=0.42..32486.93 rows=12339 width=53) (actual time=0.022..0.035 rows=10 loops=1)
        Index Cond: ((user_id = 1) AND (ROW(created_at, id) < ROW('2026-07-06 23:26:20.617696'::timestamp without time zone, 126799)))
        Buffers: shared hit=13
Planning Time: 0.108 ms
Execution Time: 0.051 ms
```

### Cold user 100000 (4 orders)

#### Offset, page 1

```ruby
Order.page_by_offset(100000, page: 1)
```

```
EXPLAIN (ANALYZE, BUFFERS) SELECT "orders".* FROM "orders" WHERE "orders"."user_id" = 100000 ORDER BY "orders"."created_at" DESC, "orders"."id" DESC LIMIT 10 OFFSET 0

-- Run 1
Limit  (cost=0.42..42.50 rows=10 width=53) (actual time=0.018..0.025 rows=4 loops=1)
  Buffers: shared hit=7
  ->  Index Scan using orders_user_created_id_desc on orders  (cost=0.42..88.79 rows=21 width=53) (actual time=0.017..0.024 rows=4 loops=1)
        Index Cond: (user_id = 100000)
        Buffers: shared hit=7
Planning Time: 0.092 ms
Execution Time: 0.038 ms

-- Run 2
Limit  (cost=0.42..42.50 rows=10 width=53) (actual time=0.019..0.026 rows=4 loops=1)
  Buffers: shared hit=7
  ->  Index Scan using orders_user_created_id_desc on orders  (cost=0.42..88.79 rows=21 width=53) (actual time=0.018..0.024 rows=4 loops=1)
        Index Cond: (user_id = 100000)
        Buffers: shared hit=7
Planning Time: 0.095 ms
Execution Time: 0.039 ms

-- Run 3
Limit  (cost=0.42..42.50 rows=10 width=53) (actual time=0.021..0.029 rows=4 loops=1)
  Buffers: shared hit=7
  ->  Index Scan using orders_user_created_id_desc on orders  (cost=0.42..88.79 rows=21 width=53) (actual time=0.020..0.027 rows=4 loops=1)
        Index Cond: (user_id = 100000)
        Buffers: shared hit=7
Planning Time: 0.108 ms
Execution Time: 0.044 ms
```

#### Cursor, first page

```ruby
Order.page_after(100000)
```

```
EXPLAIN (ANALYZE, BUFFERS) SELECT "orders".* FROM "orders" WHERE "orders"."user_id" = 100000 ORDER BY "orders"."created_at" DESC, "orders"."id" DESC LIMIT 10

-- Run 1
Limit  (cost=0.42..42.50 rows=10 width=53) (actual time=0.020..0.027 rows=4 loops=1)
  Buffers: shared hit=7
  ->  Index Scan using orders_user_created_id_desc on orders  (cost=0.42..88.79 rows=21 width=53) (actual time=0.019..0.025 rows=4 loops=1)
        Index Cond: (user_id = 100000)
        Buffers: shared hit=7
Planning Time: 0.095 ms
Execution Time: 0.040 ms

-- Run 2
Limit  (cost=0.42..42.50 rows=10 width=53) (actual time=0.020..0.027 rows=4 loops=1)
  Buffers: shared hit=7
  ->  Index Scan using orders_user_created_id_desc on orders  (cost=0.42..88.79 rows=21 width=53) (actual time=0.019..0.026 rows=4 loops=1)
        Index Cond: (user_id = 100000)
        Buffers: shared hit=7
Planning Time: 0.095 ms
Execution Time: 0.041 ms

-- Run 3
Limit  (cost=0.42..42.50 rows=10 width=53) (actual time=0.126..0.139 rows=4 loops=1)
  Buffers: shared hit=7
  ->  Index Scan using orders_user_created_id_desc on orders  (cost=0.42..88.79 rows=21 width=53) (actual time=0.124..0.136 rows=4 loops=1)
        Index Cond: (user_id = 100000)
        Buffers: shared hit=7
Planning Time: 0.177 ms
Execution Time: 0.164 ms
```

## Final indexes: page by offset
After `20261226172912` dropped `index_orders_on_user_id`; `orders_user_created_id_desc` is the only index starting with `user_id`. Measured 2026-12-27 after `VACUUM (INDEX_CLEANUP ON, ANALYZE) orders`.

- **Page 1** (median 0.051 ms) and the **cold user** (0.041 ms) are unchanged: Index Scan, no sort.
- **`OFFSET 9990`** (median 31.4 ms) keeps the bitmap + top-N sort plan; its bitmap scan now runs on `orders_user_created_id_desc` (109 index buffers, was 19 on the smaller `(user_id)` index). Same cost as before the drop, so dropping the index lost nothing.

### Hot user 1 (21536 orders)

#### Offset, page 1

```ruby
Order.page_by_offset(1, page: 1)
```

```
EXPLAIN (ANALYZE, BUFFERS) SELECT "orders".* FROM "orders" WHERE "orders"."user_id" = 1 ORDER BY "orders"."created_at" DESC, "orders"."id" DESC LIMIT 10 OFFSET 0

-- Run 1
Limit  (cost=0.42..21.54 rows=10 width=53) (actual time=0.025..0.041 rows=10 loops=1)
  Buffers: shared hit=13
  ->  Index Scan using orders_user_created_id_desc on orders  (cost=0.42..44556.42 rows=21100 width=53) (actual time=0.024..0.039 rows=10 loops=1)
        Index Cond: (user_id = 1)
        Buffers: shared hit=13
Planning Time: 0.105 ms
Execution Time: 0.055 ms

-- Run 2
Limit  (cost=0.42..21.54 rows=10 width=53) (actual time=0.023..0.037 rows=10 loops=1)
  Buffers: shared hit=13
  ->  Index Scan using orders_user_created_id_desc on orders  (cost=0.42..44556.42 rows=21100 width=53) (actual time=0.022..0.036 rows=10 loops=1)
        Index Cond: (user_id = 1)
        Buffers: shared hit=13
Planning Time: 0.090 ms
Execution Time: 0.051 ms

-- Run 3
Limit  (cost=0.42..21.54 rows=10 width=53) (actual time=0.015..0.025 rows=10 loops=1)
  Buffers: shared hit=13
  ->  Index Scan using orders_user_created_id_desc on orders  (cost=0.42..44556.42 rows=21100 width=53) (actual time=0.015..0.024 rows=10 loops=1)
        Index Cond: (user_id = 1)
        Buffers: shared hit=13
Planning Time: 0.067 ms
Execution Time: 0.036 ms
```

#### Offset, page 1000 (OFFSET 9990)

```ruby
Order.page_by_offset(1, page: 1000)
```

```
EXPLAIN (ANALYZE, BUFFERS) SELECT "orders".* FROM "orders" WHERE "orders"."user_id" = 1 ORDER BY "orders"."created_at" DESC, "orders"."id" DESC LIMIT 10 OFFSET 9990

-- Run 1
Limit  (cost=13937.29..13937.31 rows=10 width=53) (actual time=30.929..30.934 rows=10 loops=1)
  Buffers: shared hit=9798
  ->  Sort  (cost=13912.31..13965.06 rows=21100 width=53) (actual time=29.143..30.518 rows=10000 loops=1)
        Sort Key: created_at DESC, id DESC
        Sort Method: top-N heapsort  Memory: 2875kB
        Buffers: shared hit=9798
        ->  Bitmap Heap Scan on orders  (cost=583.95..12404.96 rows=21100 width=53) (actual time=3.861..19.120 rows=21536 loops=1)
              Recheck Cond: (user_id = 1)
              Heap Blocks: exact=9689
              Buffers: shared hit=9798
              ->  Bitmap Index Scan on orders_user_created_id_desc  (cost=0.00..578.67 rows=21100 width=0) (actual time=2.333..2.333 rows=21536 loops=1)
                    Index Cond: (user_id = 1)
                    Buffers: shared hit=109
Planning Time: 0.092 ms
Execution Time: 31.421 ms

-- Run 2
Limit  (cost=13937.29..13937.31 rows=10 width=53) (actual time=31.448..31.453 rows=10 loops=1)
  Buffers: shared hit=9798
  ->  Sort  (cost=13912.31..13965.06 rows=21100 width=53) (actual time=29.587..31.045 rows=10000 loops=1)
        Sort Key: created_at DESC, id DESC
        Sort Method: top-N heapsort  Memory: 2875kB
        Buffers: shared hit=9798
        ->  Bitmap Heap Scan on orders  (cost=583.95..12404.96 rows=21100 width=53) (actual time=3.763..19.521 rows=21536 loops=1)
              Recheck Cond: (user_id = 1)
              Heap Blocks: exact=9689
              Buffers: shared hit=9798
              ->  Bitmap Index Scan on orders_user_created_id_desc  (cost=0.00..578.67 rows=21100 width=0) (actual time=2.117..2.118 rows=21536 loops=1)
                    Index Cond: (user_id = 1)
                    Buffers: shared hit=109
Planning Time: 0.108 ms
Execution Time: 31.899 ms

-- Run 3
Limit  (cost=13937.29..13937.31 rows=10 width=53) (actual time=29.942..29.946 rows=10 loops=1)
  Buffers: shared hit=9798
  ->  Sort  (cost=13912.31..13965.06 rows=21100 width=53) (actual time=28.197..29.564 rows=10000 loops=1)
        Sort Key: created_at DESC, id DESC
        Sort Method: top-N heapsort  Memory: 2875kB
        Buffers: shared hit=9798
        ->  Bitmap Heap Scan on orders  (cost=583.95..12404.96 rows=21100 width=53) (actual time=3.472..18.256 rows=21536 loops=1)
              Recheck Cond: (user_id = 1)
              Heap Blocks: exact=9689
              Buffers: shared hit=9798
              ->  Bitmap Index Scan on orders_user_created_id_desc  (cost=0.00..578.67 rows=21100 width=0) (actual time=2.031..2.031 rows=21536 loops=1)
                    Index Cond: (user_id = 1)
                    Buffers: shared hit=109
Planning Time: 0.103 ms
Execution Time: 30.396 ms
```

### Cold user 100000 (4 orders)

#### Offset, page 1

```ruby
Order.page_by_offset(100000, page: 1)
```

```
EXPLAIN (ANALYZE, BUFFERS) SELECT "orders".* FROM "orders" WHERE "orders"."user_id" = 100000 ORDER BY "orders"."created_at" DESC, "orders"."id" DESC LIMIT 10 OFFSET 0

-- Run 1
Limit  (cost=0.42..42.50 rows=10 width=53) (actual time=0.019..0.027 rows=4 loops=1)
  Buffers: shared hit=7
  ->  Index Scan using orders_user_created_id_desc on orders  (cost=0.42..88.79 rows=21 width=53) (actual time=0.019..0.026 rows=4 loops=1)
        Index Cond: (user_id = 100000)
        Buffers: shared hit=7
Planning Time: 0.104 ms
Execution Time: 0.041 ms

-- Run 2
Limit  (cost=0.42..42.50 rows=10 width=53) (actual time=0.020..0.028 rows=4 loops=1)
  Buffers: shared hit=7
  ->  Index Scan using orders_user_created_id_desc on orders  (cost=0.42..88.79 rows=21 width=53) (actual time=0.019..0.026 rows=4 loops=1)
        Index Cond: (user_id = 100000)
        Buffers: shared hit=7
Planning Time: 0.097 ms
Execution Time: 0.041 ms

-- Run 3
Limit  (cost=0.42..42.50 rows=10 width=53) (actual time=0.031..0.041 rows=4 loops=1)
  Buffers: shared hit=7
  ->  Index Scan using orders_user_created_id_desc on orders  (cost=0.42..88.79 rows=21 width=53) (actual time=0.030..0.039 rows=4 loops=1)
        Index Cond: (user_id = 100000)
        Buffers: shared hit=7
Planning Time: 0.200 ms
Execution Time: 0.067 ms
```
