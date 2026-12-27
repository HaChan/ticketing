# Raw runs: daily revenue

Raw `EXPLAIN` output for [Index lab: daily revenue report](../index-lab.md#comparison). The medians are in the summary.

## Base Line
### Hot event 1 (99,807 orders)

```ruby
Order.daily_revenue(1)
```

```
EXPLAIN ANALYZE SELECT SUM("orders"."amount_cents") AS "sum_amount_cents", DATE(created_at) AS "date_created_at" FROM "orders" WHERE "orders"."event_id" = 1 AND "orders"."created_at" BETWEEN '2026-11-25 17:31:32.299687' AND '2026-12-25 17:31:32.300095' AND "orders"."status" = 'paid' GROUP BY DATE(created_at) ORDER BY DATE(created_at)

-- Run 1
GroupAggregate  (cost=15025.20..15196.00 rows=7591 width=36) (actual time=237.374..238.585 rows=31 loops=1)
  Group Key: (date(created_at))
  ->  Sort  (cost=15025.20..15044.18 rows=7591 width=12) (actual time=237.301..237.785 rows=7388 loops=1)
        Sort Key: (date(created_at))
        Sort Method: quicksort  Memory: 481kB
        ->  Bitmap Heap Scan on orders  (cost=1158.32..14535.96 rows=7591 width=12) (actual time=8.579..233.658 rows=7388 loops=1)
              Recheck Cond: (event_id = 1)
              Filter: ((created_at >= '2026-11-25 17:31:32.299687'::timestamp without time zone) AND (created_at <= '2026-12-25 17:31:32.300095'::timestamp without time zone) AND ((status)::text = 'paid'::text))
              Rows Removed by Filter: 92419
              Heap Blocks: exact=11363
              ->  Bitmap Index Scan on index_orders_on_event_id  (cost=0.00..1156.42 rows=99733 width=0) (actual time=6.723..6.723 rows=99807 loops=1)
                    Index Cond: (event_id = 1)
Planning Time: 1.448 ms
Execution Time: 238.934 ms

-- Run 2
GroupAggregate  (cost=15025.20..15196.00 rows=7591 width=36) (actual time=43.488..44.826 rows=31 loops=1)
  Group Key: (date(created_at))
  ->  Sort  (cost=15025.20..15044.18 rows=7591 width=12) (actual time=43.459..44.035 rows=7388 loops=1)
        Sort Key: (date(created_at))
        Sort Method: quicksort  Memory: 481kB
        ->  Bitmap Heap Scan on orders  (cost=1158.32..14535.96 rows=7591 width=12) (actual time=5.759..42.118 rows=7388 loops=1)
              Recheck Cond: (event_id = 1)
              Filter: ((created_at >= '2026-11-25 17:31:32.299687'::timestamp without time zone) AND (created_at <= '2026-12-25 17:31:32.300095'::timestamp without time zone) AND ((status)::text = 'paid'::text))
              Rows Removed by Filter: 92419
              Heap Blocks: exact=11363
              ->  Bitmap Index Scan on index_orders_on_event_id  (cost=0.00..1156.42 rows=99733 width=0) (actual time=4.000..4.000 rows=99807 loops=1)
                    Index Cond: (event_id = 1)
Planning Time: 0.136 ms
Execution Time: 45.094 ms

-- Run 3
GroupAggregate  (cost=15025.20..15196.00 rows=7591 width=36) (actual time=60.959..62.182 rows=31 loops=1)
  Group Key: (date(created_at))
  ->  Sort  (cost=15025.20..15044.18 rows=7591 width=12) (actual time=60.928..61.439 rows=7388 loops=1)
        Sort Key: (date(created_at))
        Sort Method: quicksort  Memory: 481kB
        ->  Bitmap Heap Scan on orders  (cost=1158.32..14535.96 rows=7591 width=12) (actual time=5.848..59.472 rows=7388 loops=1)
              Recheck Cond: (event_id = 1)
              Filter: ((created_at >= '2026-11-25 17:31:32.299687'::timestamp without time zone) AND (created_at <= '2026-12-25 17:31:32.300095'::timestamp without time zone) AND ((status)::text = 'paid'::text))
              Rows Removed by Filter: 92419
              Heap Blocks: exact=11363
              ->  Bitmap Index Scan on index_orders_on_event_id  (cost=0.00..1156.42 rows=99733 width=0) (actual time=4.106..4.106 rows=99807 loops=1)
                    Index Cond: (event_id = 1)
Planning Time: 0.163 ms
Execution Time: 62.467 ms
```

### Cold event 1000 (338 orders)

```ruby
Order.daily_revenue(1000)
```

```
EXPLAIN ANALYZE SELECT SUM("orders"."amount_cents") AS "sum_amount_cents", DATE(created_at) AS "date_created_at" FROM "orders" WHERE "orders"."event_id" = 1000 AND "orders"."created_at" BETWEEN '2026-11-25 17:31:32.299687' AND '2026-12-25 17:31:32.300095' AND "orders"."status" = 'paid' GROUP BY DATE(created_at) ORDER BY DATE(created_at)

-- Run 1
GroupAggregate  (cost=1952.06..1953.07 rows=45 width=36) (actual time=1.080..1.088 rows=15 loops=1)
  Group Key: (date(created_at))
  ->  Sort  (cost=1952.06..1952.17 rows=45 width=12) (actual time=1.073..1.074 rows=21 loops=1)
        Sort Key: (date(created_at))
        Sort Method: quicksort  Memory: 25kB
        ->  Bitmap Heap Scan on orders  (cost=8.91..1950.83 rows=45 width=12) (actual time=0.236..1.057 rows=21 loops=1)
              Recheck Cond: (event_id = 1000)
              Filter: ((created_at >= '2026-11-25 17:31:32.299687'::timestamp without time zone) AND (created_at <= '2026-12-25 17:31:32.300095'::timestamp without time zone) AND ((status)::text = 'paid'::text))
              Rows Removed by Filter: 317
              Heap Blocks: exact=332
              ->  Bitmap Index Scan on index_orders_on_event_id  (cost=0.00..8.89 rows=596 width=0) (actual time=0.180..0.180 rows=338 loops=1)
                    Index Cond: (event_id = 1000)
Planning Time: 0.114 ms
Execution Time: 1.262 ms


-- Run 2
GroupAggregate  (cost=1952.06..1953.07 rows=45 width=36) (actual time=0.823..0.832 rows=15 loops=1)
  Group Key: (date(created_at))
  ->  Sort  (cost=1952.06..1952.17 rows=45 width=12) (actual time=0.816..0.817 rows=21 loops=1)
        Sort Key: (date(created_at))
        Sort Method: quicksort  Memory: 25kB
        ->  Bitmap Heap Scan on orders  (cost=8.91..1950.83 rows=45 width=12) (actual time=0.092..0.803 rows=21 loops=1)
              Recheck Cond: (event_id = 1000)
              Filter: ((created_at >= '2026-11-25 17:31:32.299687'::timestamp without time zone) AND (created_at <= '2026-12-25 17:31:32.300095'::timestamp without time zone) AND ((status)::text = 'paid'::text))
              Rows Removed by Filter: 317
              Heap Blocks: exact=332
              ->  Bitmap Index Scan on index_orders_on_event_id  (cost=0.00..8.89 rows=596 width=0) (actual time=0.040..0.041 rows=338 loops=1)
                    Index Cond: (event_id = 1000)
Planning Time: 0.134 ms
Execution Time: 0.890 ms


-- Run 3
GroupAggregate  (cost=1952.06..1953.07 rows=45 width=36) (actual time=0.835..0.844 rows=15 loops=1)
  Group Key: (date(created_at))
  ->  Sort  (cost=1952.06..1952.17 rows=45 width=12) (actual time=0.823..0.824 rows=21 loops=1)
        Sort Key: (date(created_at))
        Sort Method: quicksort  Memory: 25kB
        ->  Bitmap Heap Scan on orders  (cost=8.91..1950.83 rows=45 width=12) (actual time=0.125..0.808 rows=21 loops=1)
              Recheck Cond: (event_id = 1000)
              Filter: ((created_at >= '2026-11-25 17:31:32.299687'::timestamp without time zone) AND (created_at <= '2026-12-25 17:31:32.300095'::timestamp without time zone) AND ((status)::text = 'paid'::text))
              Rows Removed by Filter: 317
              Heap Blocks: exact=332
              ->  Bitmap Index Scan on index_orders_on_event_id  (cost=0.00..8.89 rows=596 width=0) (actual time=0.062..0.062 rows=338 loops=1)
                    Index Cond: (event_id = 1000)
Planning Time: 0.173 ms
Execution Time: 0.989 ms

```

## Added Index on [event_id, created_at]
### Hot event 1 (99,807 orders)

```ruby
Order.daily_revenue(1)
```

```
EXPLAIN (ANALYZE, BUFFERS) SELECT SUM("orders"."amount_cents") AS "sum_amount_cents", DATE(created_at) AS "date_created_at" FROM "orders" WHERE "orders"."event_id" = 1 AND "orders"."created_at" BETWEEN '2026-11-25 00:00:00' AND '2026-12-25 19:43:09.473264' AND "orders"."status" = 'paid' GROUP BY DATE(created_at) ORDER BY DATE(created_at)

-- Run 1
GroupAggregate  (cost=11872.11..12040.16 rows=7469 width=36) (actual time=10.599..12.025 rows=31 loops=1)
  Group Key: (date(created_at))
  Buffers: shared hit=6014
  ->  Sort  (cost=11872.11..11890.78 rows=7469 width=12) (actual time=10.498..11.091 rows=7561 loops=1)
        Sort Key: (date(created_at))
        Sort Method: quicksort  Memory: 488kB
        Buffers: shared hit=6014
        ->  Bitmap Heap Scan on orders  (cost=233.87..11391.60 rows=7469 width=12) (actual time=1.927..9.259 rows=7561 loops=1)
              Recheck Cond: ((event_id = 1) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone))
              Filter: ((status)::text = 'paid'::text)
              Rows Removed by Filter: 849
              Heap Blocks: exact=5979
              Buffers: shared hit=6014
              ->  Bitmap Index Scan on index_orders_on_event_id_and_created_at  (cost=0.00..232.00 rows=8286 width=0) (actual time=1.052..1.053 rows=8410 loops=1)
                    Index Cond: ((event_id = 1) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone))
                    Buffers: shared hit=35
Planning:
  Buffers: shared hit=26
Planning Time: 1.130 ms
Execution Time: 12.489 ms

-- Run 2
GroupAggregate  (cost=11872.11..12040.16 rows=7469 width=36) (actual time=27.034..28.375 rows=31 loops=1)
  Group Key: (date(created_at))
  Buffers: shared hit=6014
  ->  Sort  (cost=11872.11..11890.78 rows=7469 width=12) (actual time=26.933..27.474 rows=7561 loops=1)
        Sort Key: (date(created_at))
        Sort Method: quicksort  Memory: 488kB
        Buffers: shared hit=6014
        ->  Bitmap Heap Scan on orders  (cost=233.87..11391.60 rows=7469 width=12) (actual time=2.683..25.325 rows=7561 loops=1)
              Recheck Cond: ((event_id = 1) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone))
              Filter: ((status)::text = 'paid'::text)
              Rows Removed by Filter: 849
              Heap Blocks: exact=5979
              Buffers: shared hit=6014
              ->  Bitmap Index Scan on index_orders_on_event_id_and_created_at  (cost=0.00..232.00 rows=8286 width=0) (actual time=1.792..1.793 rows=8410 loops=1)
                    Index Cond: ((event_id = 1) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone))
                    Buffers: shared hit=35
Planning Time: 0.745 ms
Execution Time: 28.519 ms


-- Run 3
GroupAggregate  (cost=11872.11..12040.16 rows=7469 width=36) (actual time=10.928..12.206 rows=31 loops=1)
  Group Key: (date(created_at))
  Buffers: shared hit=6014
  ->  Sort  (cost=11872.11..11890.78 rows=7469 width=12) (actual time=10.855..11.366 rows=7561 loops=1)
        Sort Key: (date(created_at))
        Sort Method: quicksort  Memory: 488kB
        Buffers: shared hit=6014
        ->  Bitmap Heap Scan on orders  (cost=233.87..11391.60 rows=7469 width=12) (actual time=1.846..9.773 rows=7561 loops=1)
              Recheck Cond: ((event_id = 1) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone))
              Filter: ((status)::text = 'paid'::text)
              Rows Removed by Filter: 849
              Heap Blocks: exact=5979
              Buffers: shared hit=6014
              ->  Bitmap Index Scan on index_orders_on_event_id_and_created_at  (cost=0.00..232.00 rows=8286 width=0) (actual time=0.900..0.901 rows=8410 loops=1)
                    Index Cond: ((event_id = 1) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone))
                    Buffers: shared hit=35
Planning Time: 0.119 ms
Execution Time: 12.241 ms

```

### Cold event 1000 (338 orders)

```ruby
Order.daily_revenue(1000)
```

```
EXPLAIN (ANALYZE, BUFFERS) SELECT SUM("orders"."amount_cents") AS "sum_amount_cents", DATE(created_at) AS "date_created_at" FROM "orders" WHERE "orders"."event_id" = 1000 AND "orders"."created_at" BETWEEN '2026-11-25 00:00:00' AND '2026-12-25 19:43:09.473264' AND "orders"."status" = 'paid' GROUP BY DATE(created_at) ORDER BY DATE(created_at)

-- Run 1
GroupAggregate  (cost=201.23..202.26 rows=46 width=36) (actual time=0.712..0.721 rows=16 loops=1)
  Group Key: (date(created_at))
  Buffers: shared hit=25 read=2
  ->  Sort  (cost=201.23..201.34 rows=46 width=12) (actual time=0.705..0.707 rows=23 loops=1)
        Sort Key: (date(created_at))
        Sort Method: quicksort  Memory: 25kB
        Buffers: shared hit=25 read=2
        ->  Bitmap Heap Scan on orders  (cost=5.07..199.96 rows=46 width=12) (actual time=0.594..0.692 rows=23 loops=1)
              Recheck Cond: ((event_id = 1000) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone))
              Filter: ((status)::text = 'paid'::text)
              Rows Removed by Filter: 1
              Heap Blocks: exact=24
              Buffers: shared hit=25 read=2
              ->  Bitmap Index Scan on index_orders_on_event_id_and_created_at  (cost=0.00..5.06 rows=51 width=0) (actual time=0.527..0.527 rows=24 loops=1)
                    Index Cond: ((event_id = 1000) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone))
                    Buffers: shared hit=1 read=2
Planning Time: 0.352 ms
Execution Time: 0.835 ms



-- Run 2
GroupAggregate  (cost=201.23..202.26 rows=46 width=36) (actual time=0.085..0.095 rows=16 loops=1)
  Group Key: (date(created_at))
  Buffers: shared hit=27
  ->  Sort  (cost=201.23..201.34 rows=46 width=12) (actual time=0.079..0.081 rows=23 loops=1)
        Sort Key: (date(created_at))
        Sort Method: quicksort  Memory: 25kB
        Buffers: shared hit=27
        ->  Bitmap Heap Scan on orders  (cost=5.07..199.96 rows=46 width=12) (actual time=0.030..0.070 rows=23 loops=1)
              Recheck Cond: ((event_id = 1000) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone))
              Filter: ((status)::text = 'paid'::text)
              Rows Removed by Filter: 1
              Heap Blocks: exact=24
              Buffers: shared hit=27
              ->  Bitmap Index Scan on index_orders_on_event_id_and_created_at  (cost=0.00..5.06 rows=51 width=0) (actual time=0.018..0.018 rows=24 loops=1)
                    Index Cond: ((event_id = 1000) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone))
                    Buffers: shared hit=3
Planning Time: 0.116 ms
Execution Time: 0.124 ms


-- Run 3
GroupAggregate  (cost=201.23..202.26 rows=46 width=36) (actual time=0.087..0.096 rows=16 loops=1)
  Group Key: (date(created_at))
  Buffers: shared hit=27
  ->  Sort  (cost=201.23..201.34 rows=46 width=12) (actual time=0.081..0.083 rows=23 loops=1)
        Sort Key: (date(created_at))
        Sort Method: quicksort  Memory: 25kB
        Buffers: shared hit=27
        ->  Bitmap Heap Scan on orders  (cost=5.07..199.96 rows=46 width=12) (actual time=0.030..0.071 rows=23 loops=1)
              Recheck Cond: ((event_id = 1000) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone))
              Filter: ((status)::text = 'paid'::text)
              Rows Removed by Filter: 1
              Heap Blocks: exact=24
              Buffers: shared hit=27
              ->  Bitmap Index Scan on index_orders_on_event_id_and_created_at  (cost=0.00..5.06 rows=51 width=0) (actual time=0.018..0.018 rows=24 loops=1)
                    Index Cond: ((event_id = 1000) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone))
                    Buffers: shared hit=3
Planning Time: 0.127 ms
Execution Time: 0.126 ms

```

## Added Partial Index on status paid with \[event_id, created_at\]
### Hot event 1 (99,807 orders)

```ruby
Order.daily_revenue(1)
```

```
EXPLAIN (ANALYZE, BUFFERS) SELECT SUM("orders"."amount_cents") AS "sum_amount_cents", DATE(created_at) AS "date_created_at" FROM "orders" WHERE "orders"."event_id" = 1 AND "orders"."created_at" BETWEEN '2026-11-25 00:00:00' AND '2026-12-25 19:43:09.473264' AND "orders"."status" = 'paid' GROUP BY DATE(created_at) ORDER BY DATE(created_at)

-- Run 1
GroupAggregate  (cost=11541.11..11711.19 rows=7559 width=36) (actual time=13.360..14.719 rows=31 loops=1)
  Group Key: (date(created_at))
  Buffers: shared hit=5548 read=32
  ->  Sort  (cost=11541.11..11560.01 rows=7559 width=12) (actual time=13.236..13.795 rows=7561 loops=1)
        Sort Key: (date(created_at))
        Sort Method: quicksort  Memory: 488kB
        Buffers: shared hit=5548 read=32
        ->  Bitmap Heap Scan on orders  (cost=216.80..11054.16 rows=7559 width=12) (actual time=5.063..12.066 rows=7561 loops=1)
              Recheck Cond: ((event_id = 1) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone) AND ((status)::text = 'paid'::text))
              Heap Blocks: exact=5548
              Buffers: shared hit=5548 read=32
              ->  Bitmap Index Scan on orders_paid_event_created  (cost=0.00..214.91 rows=7559 width=0) (actual time=4.226..4.227 rows=7561 loops=1)
                    Index Cond: ((event_id = 1) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone))
                    Buffers: shared read=32
Planning:
  Buffers: shared hit=22 read=1
Planning Time: 0.965 ms
Execution Time: 14.758 ms


-- Run 2
GroupAggregate  (cost=11541.11..11711.19 rows=7559 width=36) (actual time=9.938..11.228 rows=31 loops=1)
  Group Key: (date(created_at))
  Buffers: shared hit=5580
  ->  Sort  (cost=11541.11..11560.01 rows=7559 width=12) (actual time=9.864..10.431 rows=7561 loops=1)
        Sort Key: (date(created_at))
        Sort Method: quicksort  Memory: 488kB
        Buffers: shared hit=5580
        ->  Bitmap Heap Scan on orders  (cost=216.80..11054.16 rows=7559 width=12) (actual time=1.565..8.777 rows=7561 loops=1)
              Recheck Cond: ((event_id = 1) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone) AND ((status)::text = 'paid'::text))
              Heap Blocks: exact=5548
              Buffers: shared hit=5580
              ->  Bitmap Index Scan on orders_paid_event_created  (cost=0.00..214.91 rows=7559 width=0) (actual time=0.803..0.804 rows=7561 loops=1)
                    Index Cond: ((event_id = 1) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone))
                    Buffers: shared hit=32
Planning Time: 0.183 ms
Execution Time: 11.266 ms


-- Run 3
GroupAggregate  (cost=11541.11..11711.19 rows=7559 width=36) (actual time=9.596..10.873 rows=31 loops=1)
  Group Key: (date(created_at))
  Buffers: shared hit=5580
  ->  Sort  (cost=11541.11..11560.01 rows=7559 width=12) (actual time=9.523..10.037 rows=7561 loops=1)
        Sort Key: (date(created_at))
        Sort Method: quicksort  Memory: 488kB
        Buffers: shared hit=5580
        ->  Bitmap Heap Scan on orders  (cost=216.80..11054.16 rows=7559 width=12) (actual time=1.732..8.419 rows=7561 loops=1)
              Recheck Cond: ((event_id = 1) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone) AND ((status)::text = 'paid'::text))
              Heap Blocks: exact=5548
              Buffers: shared hit=5580
              ->  Bitmap Index Scan on orders_paid_event_created  (cost=0.00..214.91 rows=7559 width=0) (actual time=0.865..0.865 rows=7561 loops=1)
                    Index Cond: ((event_id = 1) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone))
                    Buffers: shared hit=32
Planning Time: 0.137 ms
Execution Time: 10.908 ms

```

### Cold event 1000 (338 orders)

```ruby
Order.daily_revenue(1000)
```

```
EXPLAIN (ANALYZE, BUFFERS) SELECT SUM("orders"."amount_cents") AS "sum_amount_cents", DATE(created_at) AS "date_created_at" FROM "orders" WHERE "orders"."event_id" = 1000 AND "orders"."created_at" BETWEEN '2026-11-25 00:00:00' AND '2026-12-25 19:43:09.473264' AND "orders"."status" = 'paid' GROUP BY DATE(created_at) ORDER BY DATE(created_at)

-- Run 1
GroupAggregate  (cost=174.96..175.95 rows=44 width=36) (actual time=0.372..0.382 rows=16 loops=1)
  Group Key: (date(created_at))
  Buffers: shared hit=24 read=2
  ->  Sort  (cost=174.96..175.07 rows=44 width=12) (actual time=0.366..0.368 rows=23 loops=1)
        Sort Key: (date(created_at))
        Sort Method: quicksort  Memory: 25kB
        Buffers: shared hit=24 read=2
        ->  Bitmap Heap Scan on orders  (cost=4.99..173.76 rows=44 width=12) (actual time=0.316..0.355 rows=23 loops=1)
              Recheck Cond: ((event_id = 1000) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone) AND ((status)::text = 'paid'::text))
              Heap Blocks: exact=23
              Buffers: shared hit=24 read=2
              ->  Bitmap Index Scan on orders_paid_event_created  (cost=0.00..4.97 rows=44 width=0) (actual time=0.303..0.303 rows=23 loops=1)
                    Index Cond: ((event_id = 1000) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone))
                    Buffers: shared hit=1 read=2
Planning Time: 0.133 ms
Execution Time: 0.410 ms


-- Run 2
GroupAggregate  (cost=174.96..175.95 rows=44 width=36) (actual time=0.083..0.093 rows=16 loops=1)
  Group Key: (date(created_at))
  Buffers: shared hit=26
  ->  Sort  (cost=174.96..175.07 rows=44 width=12) (actual time=0.078..0.079 rows=23 loops=1)
        Sort Key: (date(created_at))
        Sort Method: quicksort  Memory: 25kB
        Buffers: shared hit=26
        ->  Bitmap Heap Scan on orders  (cost=4.99..173.76 rows=44 width=12) (actual time=0.031..0.068 rows=23 loops=1)
              Recheck Cond: ((event_id = 1000) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone) AND ((status)::text = 'paid'::text))
              Heap Blocks: exact=23
              Buffers: shared hit=26
              ->  Bitmap Index Scan on orders_paid_event_created  (cost=0.00..4.97 rows=44 width=0) (actual time=0.021..0.021 rows=23 loops=1)
                    Index Cond: ((event_id = 1000) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone))
                    Buffers: shared hit=3
Planning Time: 0.159 ms
Execution Time: 0.125 ms


-- Run 3
GroupAggregate  (cost=174.96..175.95 rows=44 width=36) (actual time=0.079..0.088 rows=16 loops=1)
  Group Key: (date(created_at))
  Buffers: shared hit=26
  ->  Sort  (cost=174.96..175.07 rows=44 width=12) (actual time=0.073..0.074 rows=23 loops=1)
        Sort Key: (date(created_at))
        Sort Method: quicksort  Memory: 25kB
        Buffers: shared hit=26
        ->  Bitmap Heap Scan on orders  (cost=4.99..173.76 rows=44 width=12) (actual time=0.028..0.063 rows=23 loops=1)
              Recheck Cond: ((event_id = 1000) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone) AND ((status)::text = 'paid'::text))
              Heap Blocks: exact=23
              Buffers: shared hit=26
              ->  Bitmap Index Scan on orders_paid_event_created  (cost=0.00..4.97 rows=44 width=0) (actual time=0.017..0.017 rows=23 loops=1)
                    Index Cond: ((event_id = 1000) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone))
                    Buffers: shared hit=3
Planning Time: 0.136 ms
Execution Time: 0.116 ms

```

## Added Partial Index on status paid and coverage on amount_cents with \[event_id, created_at\]
### Hot event 1 (99,807 orders)

```ruby
Order.daily_revenue(1)
```

```
EXPLAIN (ANALYZE, BUFFERS) SELECT SUM("orders"."amount_cents") AS "sum_amount_cents", DATE(created_at) AS "date_created_at" FROM "orders" WHERE "orders"."event_id" = 1 AND "orders"."created_at" BETWEEN '2026-11-25 00:00:00' AND '2026-12-25 19:43:09.473264' AND "orders"."status" = 'paid' GROUP BY DATE(created_at) ORDER BY DATE(created_at)

-- Run 1
GroupAggregate  (cost=876.34..1055.71 rows=7972 width=36) (actual time=6.441..7.616 rows=31 loops=1)
  Group Key: (date(created_at))
  Buffers: shared hit=1 read=41
  ->  Sort  (cost=876.34..896.27 rows=7972 width=12) (actual time=6.337..6.727 rows=7561 loops=1)
        Sort Key: (date(created_at))
        Sort Method: quicksort  Memory: 488kB
        Buffers: shared hit=1 read=41
        ->  Index Only Scan using orders_paid_event_created_cov on orders  (cost=0.42..359.73 rows=7972 width=12) (actual time=0.321..5.375 rows=7561 loops=1)
              Index Cond: ((event_id = 1) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone))
              Heap Fetches: 0
              Buffers: shared hit=1 read=41
Planning:
  Buffers: shared hit=30 dirtied=4
Planning Time: 0.372 ms
Execution Time: 7.646 ms


-- Run 2
GroupAggregate  (cost=876.34..1055.71 rows=7972 width=36) (actual time=2.354..3.563 rows=31 loops=1)
  Group Key: (date(created_at))
  Buffers: shared hit=42
  ->  Sort  (cost=876.34..896.27 rows=7972 width=12) (actual time=2.309..2.751 rows=7561 loops=1)
        Sort Key: (date(created_at))
        Sort Method: quicksort  Memory: 488kB
        Buffers: shared hit=42
        ->  Index Only Scan using orders_paid_event_created_cov on orders  (cost=0.42..359.73 rows=7972 width=12) (actual time=0.022..1.433 rows=7561 loops=1)
              Index Cond: ((event_id = 1) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone))
              Heap Fetches: 0
              Buffers: shared hit=42
Planning Time: 0.152 ms
Execution Time: 3.593 ms


-- Run 3
GroupAggregate  (cost=876.34..1055.71 rows=7972 width=36) (actual time=2.446..3.604 rows=31 loops=1)
  Group Key: (date(created_at))
  Buffers: shared hit=42
  ->  Sort  (cost=876.34..896.27 rows=7972 width=12) (actual time=2.308..2.703 rows=7561 loops=1)
        Sort Key: (date(created_at))
        Sort Method: quicksort  Memory: 488kB
        Buffers: shared hit=42
        ->  Index Only Scan using orders_paid_event_created_cov on orders  (cost=0.42..359.73 rows=7972 width=12) (actual time=0.023..1.447 rows=7561 loops=1)
              Index Cond: ((event_id = 1) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone))
              Heap Fetches: 0
              Buffers: shared hit=42
Planning Time: 0.151 ms
Execution Time: 3.634 ms

```

### Cold event 1000 (338 orders)

```ruby
Order.daily_revenue(1000)
```

```
EXPLAIN (ANALYZE, BUFFERS) SELECT SUM("orders"."amount_cents") AS "sum_amount_cents", DATE(created_at) AS "date_created_at" FROM "orders" WHERE "orders"."event_id" = 1000 AND "orders"."created_at" BETWEEN '2026-11-25 00:00:00' AND '2026-12-25 19:43:09.473264' AND "orders"."status" = 'paid' GROUP BY DATE(created_at) ORDER BY DATE(created_at)

-- Run 1
GroupAggregate  (cost=6.85..7.88 rows=46 width=36) (actual time=0.334..0.344 rows=16 loops=1)
  Group Key: (date(created_at))
  Buffers: shared hit=2 read=2
  ->  Sort  (cost=6.85..6.96 rows=46 width=12) (actual time=0.327..0.329 rows=23 loops=1)
        Sort Key: (date(created_at))
        Sort Method: quicksort  Memory: 25kB
        Buffers: shared hit=2 read=2
        ->  Index Only Scan using orders_paid_event_created_cov on orders  (cost=0.42..5.58 rows=46 width=12) (actual time=0.311..0.317 rows=23 loops=1)
              Index Cond: ((event_id = 1000) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone))
              Heap Fetches: 0
              Buffers: shared hit=2 read=2
Planning Time: 0.148 ms
Execution Time: 0.369 ms


-- Run 2
GroupAggregate  (cost=6.85..7.88 rows=46 width=36) (actual time=0.042..0.051 rows=16 loops=1)
  Group Key: (date(created_at))
  Buffers: shared hit=4
  ->  Sort  (cost=6.85..6.96 rows=46 width=12) (actual time=0.036..0.037 rows=23 loops=1)
        Sort Key: (date(created_at))
        Sort Method: quicksort  Memory: 25kB
        Buffers: shared hit=4
        ->  Index Only Scan using orders_paid_event_created_cov on orders  (cost=0.42..5.58 rows=46 width=12) (actual time=0.023..0.027 rows=23 loops=1)
              Index Cond: ((event_id = 1000) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone))
              Heap Fetches: 0
              Buffers: shared hit=4
Planning Time: 0.147 ms
Execution Time: 0.075 ms


-- Run 3
GroupAggregate  (cost=6.85..7.88 rows=46 width=36) (actual time=0.046..0.058 rows=16 loops=1)
  Group Key: (date(created_at))
  Buffers: shared hit=4
  ->  Sort  (cost=6.85..6.96 rows=46 width=12) (actual time=0.040..0.041 rows=23 loops=1)
        Sort Key: (date(created_at))
        Sort Method: quicksort  Memory: 25kB
        Buffers: shared hit=4
        ->  Index Only Scan using orders_paid_event_created_cov on orders  (cost=0.42..5.58 rows=46 width=12) (actual time=0.025..0.030 rows=23 loops=1)
              Index Cond: ((event_id = 1000) AND (created_at >= '2026-11-25 00:00:00'::timestamp without time zone) AND (created_at <= '2026-12-25 19:43:09.473264'::timestamp without time zone))
              Heap Fetches: 0
              Buffers: shared hit=4
Planning Time: 0.166 ms
Execution Time: 0.085 ms

```
