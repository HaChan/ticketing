# Index lab: daily revenue report

`Order.daily_revenue(event_id)`: paid revenue per day for one event over the last 30 days, on 1M orders seeded with `bin/rails lab:seed`. Hot event 1 has 99,807 orders; cold event 1000 has 338.

## Table of contents

- [Comparison](#comparison)
- [Migration notes](#migration-notes)
- [Base Line](#base-line)
- [Added Index on [event_id, created_at]](#added-index-on-event_id-created_at)

## Comparison

Median of 3 runs. "Heap blocks" are table pages read; "Buffers" are all pages read (index + table), `hit` = from memory.

| Variant | Event | Plan | Rows from index | Removed by filter | Heap blocks | Buffers | Median |
|---|---|---|---|---|---|---|---|
| Baseline: `(event_id)` | 1 (hot) | Bitmap Heap Scan | 99,807 | 92,419 (93%) | 11,363 | not measured | 62.5 ms |
| Baseline: `(event_id)` | 1000 (cold) | Bitmap Heap Scan | 338 | 317 | 332 | not measured | 0.99 ms |
| `(event_id, created_at)` | 1 (hot) | Bitmap Heap Scan | 8,410 | 849 (10%) | 5,979 | hit=6,014 | **12.5 ms** |
| `(event_id, created_at)` | 1000 (cold) | Bitmap Heap Scan | 24 | 1 | 24 | hit=27 | **0.126 ms** |
| Partial `… WHERE status = 'paid'` | 1 / 1000 | to measure | | | | | |
| Covering `… INCLUDE (amount_cents)` | 1 / 1000 | to measure | | | | | |

What changed:
- **Baseline:** the index only narrows by event; date and status are checked after fetching each row, so 93% of fetched rows are thrown away. For the hot event it reads 11,363 of the table's 11,364 pages: as costly as a sequential scan, because rows are spread randomly (`pg_stats` correlation 0.016).
- **`(event_id, created_at)`:** the date range moves into the Index Cond, so 12× fewer rows are fetched; **5× faster** on the hot event, 8× on the cold one. The table is now nearly the whole cost (5,979 of 6,014 buffers), about one page per row.
- **Next:** a partial index removes the 10% non-paid rows from the index; a covering index can avoid the table (Index Only Scan).

Not quite like for like: the baseline used the range from `30.days.ago` (17:31) without `BUFFERS`; variant 2 starts at midnight (`beginning_of_day`), 7,561 rows kept vs 7,388.

## Migration notes

- `db/migrate/20261225194052_add_event_id_and_created_at_index_to_orders.rb` runs a plain `CREATE INDEX`, which **blocks writes** to `orders` while it builds. On a live table use `disable_ddl_transaction!` and `add_index …, algorithm: :concurrently`: slower, but inserts keep working.
- `index_orders_on_event_id` is now **redundant**: `(event_id, created_at)` serves `event_id`-only lookups too (leftmost prefix). Drop it once the final index is picked, so each insert updates one less index.
- Try variants in `bin/rails dbconsole` with `CREATE INDEX` / `DROP INDEX`; only the winner needs a migration.

## Base Line
### Event 1
```sql
EXPLAIN ANALYZE SELECT SUM("orders"."amount_cents") AS "sum_amount_cents", DATE(created_at) AS "date_created_at" FROM "orders" WHERE "orders"."event_id" = 1 AND "orders"."created_at" BETWEEN '2026-11-25 17:31:32.299687' AND '2026-12-25 17:31:32.300095' AND "orders"."status" = 'paid' GROUP BY DATE(created_at) ORDER BY DATE(created_at)
```

#### Run 1
```
                                                                                                     QUERY PLAN
---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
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
(14 rows)
```

#### Run 2

```
                                                                                                     QUERY PLAN
---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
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
(14 rows)
```

#### Run 3
```
                                                                                                     QUERY PLAN
---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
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
(14 rows)
```

### Event 1000
```sql
EXPLAIN ANALYZE SELECT SUM("orders"."amount_cents") AS "sum_amount_cents", DATE(created_at) AS "date_created_at" FROM "orders" WHERE "orders"."event_id" = 1000 AND "orders"."created_at" BETWEEN '2026-11-25 17:31:32.299687' AND '2026-12-25 17:31:32.300095' AND "orders"."status" = 'paid' GROUP BY DATE(created_at) ORDER BY DATE(created_at)
```

#### Run 1
```
                                                                                                     QUERY PLAN
---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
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
(14 rows)

```
#### Run 2
```
                                                                                                     QUERY PLAN
---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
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
(14 rows)

```
#### Run 3
```
                                                                                                     QUERY PLAN
---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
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
(14 rows)

```

## Added Index on [event_id, created_at]

### Event 1
```sql
EXPLAIN (ANALYZE, BUFFERS) SELECT SUM("orders"."amount_cents") AS "sum_amount_cents", DATE(created_at) AS "date_created_at" FROM "orders" WHERE "orders"."event_id" = 1 AND "orders"."created_at" BETWEEN '2026-11-25 00:00:00' AND '2026-12-25 19:43:09.473264' AND "orders"."status" = 'paid' GROUP BY DATE(created_at) ORDER BY DATE(created_at)
```

#### Run 1
```
                                                                                              QUERY PLAN
-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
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
(20 rows)
```

#### Run 2
```
                                                                                              QUERY PLAN
-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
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
(18 rows)

```

#### Run 3
```
                                                                                              QUERY PLAN
-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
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
(18 rows)

```

### Event 1000
```sql
EXPLAIN (ANALYZE, BUFFERS) SELECT SUM("orders"."amount_cents") AS "sum_amount_cents", DATE(created_at) AS "date_created_at" FROM "orders" WHERE "orders"."event_id" = 1000 AND "orders"."created_at" BETWEEN '2026-11-25 00:00:00' AND '2026-12-25 19:43:09.473264' AND "orders"."status" = 'paid' GROUP BY DATE(created_at) ORDER BY DATE(created_at)
```

#### Run 1
```
                                                                                                QUERY PLAN
----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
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
(18 rows)


```
#### Run 2
```
                                                                                                QUERY PLAN
----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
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
(18 rows)

```

#### Run 3
```
                                                                                                QUERY PLAN
----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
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
(18 rows)

```
