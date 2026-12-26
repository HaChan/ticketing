# Index lab: daily revenue report

`Order.daily_revenue(event_id)`: paid revenue per day for one event over the last 30 days, on 1M orders seeded with `bin/rails lab:seed`. Hot event 1 has 99,807 orders; cold event 1000 has 338.

## Table of contents

- [Comparison](#comparison)
- [Final pick](#final-pick)
- [Migration notes](#migration-notes)
  - [Partial index and prepared statements](#partial-index-and-prepared-statements)
- [Base Line](#base-line)
- [Added Index on [event_id, created_at]](#added-index-on-event_id-created_at)
- [Added Partial Index on status paid with [event_id, created_at]](#added-partial-index-on-status-paid-with-event_id-created_at)
- [Added Partial Index on status paid and coverage on amount_cents with [event_id, created_at]](#added-partial-index-on-status-paid-and-coverage-on-amount_cents-with-event_id-created_at)
- [Index lab: users orders, newest first](#index-lab-users-orders-newest-first)
  - [Pagination comparison](#pagination-comparison)
  - [Base Line](#base-line-1)

## Comparison

Median of 3 runs. "Heap blocks" are table pages read; "Buffers" are all pages read (index + table), `hit` = from memory.

| Variant | Event | Plan | Rows from index | Removed by filter | Heap blocks | Buffers | Median |
|---|---|---|---|---|---|---|---|
| Baseline: `(event_id)` | 1 (hot) | Bitmap Heap Scan | 99,807 | 92,419 (93%) | 11,363 | not measured | 62.5 ms |
| Baseline: `(event_id)` | 1000 (cold) | Bitmap Heap Scan | 338 | 317 | 332 | not measured | 0.99 ms |
| `(event_id, created_at)` | 1 (hot) | Bitmap Heap Scan | 8,410 | 849 (10%) | 5,979 | hit=6,014 | **12.5 ms** |
| `(event_id, created_at)` | 1000 (cold) | Bitmap Heap Scan | 24 | 1 | 24 | hit=27 | **0.126 ms** |
| Partial `… WHERE status = 'paid'` | 1 (hot) | Bitmap Heap Scan | 7,561 | 0 | 5,548 | hit=5,580 | **11.3 ms** |
| Partial `… WHERE status = 'paid'` | 1000 (cold) | Bitmap Heap Scan | 23 | 0 | 23 | hit=26 | **0.125 ms** |
| Partial + covering `INCLUDE (amount_cents)` | 1 (hot) | **Index Only Scan** | 7,561 | 0 | 0 (Heap Fetches: 0) | hit=42 | **3.6 ms** |
| Partial + covering `INCLUDE (amount_cents)` | 1000 (cold) | **Index Only Scan** | 23 | 0 | 0 (Heap Fetches: 0) | hit=4 | **0.085 ms** |

Index sizes: `(event_id)` 8 MB, `(event_id, created_at)` 30 MB, partial 27 MB, partial + covering 35 MB. The table is 89 MB.

What changed:
- **Baseline:** the index only narrows by event; date and status are checked after fetching each row, so 93% of fetched rows are thrown away. For the hot event it reads 11,363 of the table's 11,364 pages: as costly as a sequential scan, because rows are spread randomly (`pg_stats` correlation 0.016).
- **`(event_id, created_at)`:** the date range moves into the Index Cond, so 12× fewer rows are fetched; **5× faster** on the hot event, 8× on the cold one. The table is now nearly the whole cost (5,979 of 6,014 buffers), about one page per row.
- **Partial `WHERE status = 'paid'`:** the planner chose it over `(event_id, created_at)`, which still existed. **0 rows removed by filter**, since every entry in the index is already paid. The win is small, though: 7% fewer heap blocks (5,548 vs 5,979) and about 10% faster (11.3 vs 12.5 ms). The cold event is unchanged. The index is 10% smaller (27 vs 30 MB). Its cost: it only serves queries that say `status = 'paid'`.
- **Why so small:** the table is still nearly the whole cost, about one heap page per row. The partial index only drops the 10% of rows that were thrown away anyway; it doesn't avoid the table.
- **Partial + covering `INCLUDE (amount_cents)`:** every column the query uses is now in the index (`status` through the partial `WHERE`), so the plan is an **Index Only Scan with `Heap Fetches: 0`**: no table pages read.
  - **Hot event:** 42 buffers instead of 5,580 (133× fewer); **3.6 ms**, 3× faster than the partial index, **17× faster than the baseline** (62.5 ms).
  - **Cold event:** 4 buffers; 0.085 ms.
  - **Why `Heap Fetches` is 0:** `VACUUM` left every page all-visible (`relallvisible` = `relpages` = 11,364). Pages that change after the last vacuum get read from the table again. Today's orders land on recently written pages, so on a live table expect a few heap fetches until autovacuum runs.
  - **What's left:** the scan itself is 1.4 ms. The rest is sorting 7,561 rows by `DATE(created_at)`, then grouping. The index is already in `created_at` order, but Postgres doesn't know `DATE()` keeps that order, so it sorts anyway.
  - **Cost:** the index is 35 MB, 8 MB more than the partial index (8 bytes of `amount_cents` × ~900k paid rows), and only this query shape uses it.

Not quite like for like: the baseline used the range from `30.days.ago` (17:31) without `BUFFERS`; variant 2 starts at midnight (`beginning_of_day`), 7,561 rows kept vs 7,388.

## Final pick

Applied by `db/migrate/20261226094612_remove_redundant_order_indexes.rb`.

Kept:
- **`orders_paid_event_created_cov`**: the report index, an Index Only Scan.
- **`index_orders_on_event_id_and_created_at`**: `Event has_many :orders`, so `event.orders` and any query that doesn't filter on paid need an index that isn't partial.

Dropped:
- **`index_orders_on_event_id`**: `(event_id, created_at)` serves lookups on `event_id` alone (leftmost prefix).
- **`orders_paid_event_created`**: the covering index serves everything it did.

Checked after the migration:
- `bin/rails test`: 10 runs, 0 failures.
- `db:rollback` restores both indexes.
- `Order…explain` from Rails still shows `Index Only Scan using orders_paid_event_created_cov`.

Indexes on `orders` before: 6. After: 4 (pkey, `user_id`, `(event_id, created_at)`, covering). Each insert now updates two fewer indexes.

## Migration notes

- `db/migrate/20261225194052_add_event_id_and_created_at_index_to_orders.rb` runs a plain `CREATE INDEX`, which **blocks writes** to `orders` while it builds. On a live table use `disable_ddl_transaction!` and `add_index …, algorithm: :concurrently`: slower, but inserts keep working.
- `index_orders_on_event_id` is now **redundant**: `(event_id, created_at)` serves `event_id`-only lookups too (leftmost prefix). Dropped in the [final pick](#final-pick).
- Try variants in `bin/rails dbconsole` with `CREATE INDEX` / `DROP INDEX`; only the winner needs a migration.
- `db/migrate/20261226084719_add_partial_index_on_status_paid_with_event_id_and_created_at_to_orders.rb` first failed: Rails names an index from the table and columns only and ignores `where:`, so it got `index_orders_on_event_id_and_created_at`, the name variant 2 already uses. Fixed with `name: "orders_paid_event_created"`.
- `db/migrate/20261226092300_add_paid_event_created_cov_index_to_orders.rb` is a new migration, not an edit of variant 3's: applied migrations are history, and Rails won't run an edited one again. It gets an explicit `name:` for the same reason. Ran `VACUUM ANALYZE orders` before measuring.

### Partial index and prepared statements

Postgres can use a partial index only if it can prove the query's condition matches the index's `WHERE`.
- **With a literal** (`status = 'paid'`), it can.
- **With a bind parameter** (`status = $2`) in a *generic* plan, it can't, because the plan has to work for any value.

Checked on 2026-12-26 with `PREPARE q(bigint, text) AS … WHERE event_id = $1 AND status = $2 …` in `psql`:
- `SET plan_cache_mode = force_custom_plan`: Bitmap Index Scan on `orders_paid_event_created`.
- `SET plan_cache_mode = force_generic_plan`: Bitmap Index Scan on `index_orders_on_event_id_and_created_at`, with `Filter: status = $2`.

What that means for this app:
- **Development runs with prepared statements off.** `config.active_record.query_log_tags_enabled = true` in `config/environments/development.rb` makes Rails 8.1 set `disable_prepared_statements = true` (`activerecord-8.1.4.1/lib/active_record/railtie.rb:402`). `where(status: "paid")` reaches Postgres as `'paid'`, so the numbers above measure the custom plan.
- **Production has them on**, so Rails sends `status = $2`.
  - With the default `plan_cache_mode = auto`, Postgres uses custom plans for the first 5 executions. After that it switches to the generic plan only if the generic plan's estimated cost isn't clearly worse.
  - The generic plan can't use the cheaper index, so it will probably keep custom plans. That's likely, not guaranteed.
- **To be sure,** write the condition as a literal: `where("status = 'paid'")`.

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

## Added Partial Index on status paid with \[event_id, created_at\]

### Event 1
```sql
EXPLAIN (ANALYZE, BUFFERS) SELECT SUM("orders"."amount_cents") AS "sum_amount_cents", DATE(created_at) AS "date_created_at" FROM "orders" WHERE "orders"."event_id" = 1 AND "orders"."created_at" BETWEEN '2026-11-25 00:00:00' AND '2026-12-25 19:43:09.473264' AND "orders"."status" = 'paid' GROUP BY DATE(created_at) ORDER BY DATE(created_at)
```

#### Run 1
```
                                                                                                              QUERY PLAN
---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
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
(18 rows)

```

#### Run 2
```
                                                                                                              QUERY PLAN
---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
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
(16 rows)

```

#### Run 3
```
                                                                                                              QUERY PLAN
---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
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
(16 rows)

```

### Event 1000
```sql
EXPLAIN (ANALYZE, BUFFERS) SELECT SUM("orders"."amount_cents") AS "sum_amount_cents", DATE(created_at) AS "date_created_at" FROM "orders" WHERE "orders"."event_id" = 1000 AND "orders"."created_at" BETWEEN '2026-11-25 00:00:00' AND '2026-12-25 19:43:09.473264' AND "orders"."status" = 'paid' GROUP BY DATE(created_at) ORDER BY DATE(created_at)
```

#### Run 1
```
                                                                                                                QUERY PLAN
------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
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
(16 rows)

```

#### Run 2
```
                                                                                                                QUERY PLAN
------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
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
(16 rows)

```

#### Run 3
```
                                                                                                                QUERY PLAN
------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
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
(16 rows)

```

## Added Partial Index on status paid and coverage on amount_cents with \[event_id, created_at\]

### Event 1
```sql
EXPLAIN (ANALYZE, BUFFERS) SELECT SUM("orders"."amount_cents") AS "sum_amount_cents", DATE(created_at) AS "date_created_at" FROM "orders" WHERE "orders"."event_id" = 1 AND "orders"."created_at" BETWEEN '2026-11-25 00:00:00' AND '2026-12-25 19:43:09.473264' AND "orders"."status" = 'paid' GROUP BY DATE(created_at) ORDER BY DATE(created_at)
```

#### Run 1
```
                                                                                           QUERY PLAN
-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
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
(15 rows)

```

#### Run 2
```
                                                                                           QUERY PLAN
-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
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
(13 rows)

```

#### Run 3
```
                                                                                           QUERY PLAN
-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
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
(13 rows)

```

### Event 1000
```sql
EXPLAIN (ANALYZE, BUFFERS) SELECT SUM("orders"."amount_cents") AS "sum_amount_cents", DATE(created_at) AS "date_created_at" FROM "orders" WHERE "orders"."event_id" = 1000 AND "orders"."created_at" BETWEEN '2026-11-25 00:00:00' AND '2026-12-25 19:43:09.473264' AND "orders"."status" = 'paid' GROUP BY DATE(created_at) ORDER BY DATE(created_at)
```

#### Run 1
```
                                                                                             QUERY PLAN
----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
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
(13 rows)

```

#### Run 2
```
                                                                                             QUERY PLAN
----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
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
(13 rows)

```

#### Run 3
```
                                                                                             QUERY PLAN
----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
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
(13 rows)

```

# Index lab: users orders, newest first

`Order.page_by_offset(user_id, page:)` and `Order.page_after(user_id, cursor:)`: 10 orders a page, newest first (`ORDER BY created_at DESC, id DESC`). Hot user 1 has 21,536 orders; cold user 100000 has 4.

## Pagination comparison

Median of 3 runs, measured 2026-12-27 after `VACUUM (INDEX_CLEANUP ON, ANALYZE) orders`. Re-run with `bin/rails runner script/index_lab_pagination.rb > tmp/pagination.md`; it prints the raw plans in the format below.

Checked before measuring:
- `page_after(1)` returns the same ids as offset page 1.
- The cursor taken from the last row of offset page 1000 returns the same ids as offset page 1001.
- Walking every page by cursor returns all 21,536 orders in sort order.
- Two orders with the same `created_at` split correctly across a page boundary.

| Variant | Query | Plan | Rows read | Removed by filter | Sort keeps | Heap blocks | Median |
|---|---|---|---|---|---|---|---|
| Baseline: `(user_id)` | Offset page 1 | Bitmap Heap Scan → top-N sort | 21,536 | 0 | 10 rows, 27 kB | 9,689 | 26.0 ms |
| Baseline: `(user_id)` | Offset page 1000 (`OFFSET 9990`) | Bitmap Heap Scan → top-N sort | 21,536 | 0 | 10,000 rows, 2.9 MB | 9,689 | 41.5 ms |
| Baseline: `(user_id)` | Cursor, first page | Bitmap Heap Scan → top-N sort | 21,536 | 0 | 10 rows, 27 kB | 9,689 | 29.8 ms |
| Baseline: `(user_id)` | Cursor after row 10,000 | Bitmap Heap Scan → top-N sort | 21,536 | 10,000 (the cursor condition) | 10 rows, 27 kB | 9,689 | 26.8 ms |
| Baseline: `(user_id)` | Cold user: offset page 1 | Bitmap Heap Scan → quicksort | 4 | 0 | 4 rows | 4 | 0.066 ms |
| Baseline: `(user_id)` | Cold user: cursor, first page | Bitmap Heap Scan → quicksort | 4 | 0 | 4 rows | 4 | 0.069 ms |

What it shows:
- **Every hot-user query reads all 21,536 of the user's orders,** 9,689 table pages. The index finds the user's rows but doesn't hold them in `created_at` order, so Postgres must fetch them all and sort before it knows which 10 come first.
- **Deeper `OFFSET` costs more sort work:** the top-N sort keeps `OFFSET + LIMIT` rows, 10,000 rows (2.9 MB) on page 1000 instead of 10 (27 kB), and the query is about 1.6× slower.
- **The cursor doesn't help yet.** With only `(user_id)`, `(created_at, id) < (…)` is a Filter checked after each row is fetched, so it throws away 10,000 rows instead of skipping them. The win needs an index in the same order as the `ORDER BY`.
- **The cold user is fast either way;** 4 rows cost nothing to sort.
- **Next:** `(user_id, created_at DESC, id DESC)`. The first page should read about 10 index entries and no sort. Deep `OFFSET` should still walk 10,000 entries; the cursor should start right at its position.

Measurement note: the first attempt returned identical numbers for all 3 runs, because the Rails query cache in `bin/rails runner` replayed the first result. These runs use `ActiveRecord::Base.uncached`. A rolled-back test insert also left 2 dead index entries, which plain `VACUUM` skipped (since PostgreSQL 14 it skips index cleanup when very few pages have dead rows); `INDEX_CLEANUP ON` removed them.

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
