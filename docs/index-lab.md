# Index lab: daily revenue report

`Order.daily_revenue(event_id)`: paid revenue per day for one event over the last 30 days, on 1M orders seeded with `bin/rails lab:seed`. Hot event 1 has 99,807 orders; cold event 1000 has 338.

## Table of contents

- [Comparison](#comparison)
- [Final pick](#final-pick)
- [Migration notes](#migration-notes)
  - [Partial index and prepared statements](#partial-index-and-prepared-statements)
- [Raw runs: daily revenue](#raw-runs-daily-revenue)
- [Index lab: users orders, newest first](#index-lab-users-orders-newest-first)
  - [Pagination comparison](#pagination-comparison)
  - [Final pick: pagination](#final-pick-pagination)
  - [Raw runs: pagination](#raw-runs-pagination)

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

## Raw runs: daily revenue

All in [index-lab/daily-revenue.md](index-lab/daily-revenue.md): event 1 and event 1000, 3 runs each.

- [1. Baseline: `(event_id)`](index-lab/daily-revenue.md#base-line)
- [2. `(event_id, created_at)`](index-lab/daily-revenue.md#added-index-on-event_id-created_at)
- [3. Partial `WHERE status = 'paid'`](index-lab/daily-revenue.md#added-partial-index-on-status-paid-with-event_id-created_at)
- [4. Partial + covering `INCLUDE (amount_cents)`](index-lab/daily-revenue.md#added-partial-index-on-status-paid-and-coverage-on-amount_cents-with-event_id-created_at)

# Index lab: users orders, newest first

`Order.page_by_offset(user_id, page:)` and `Order.page_after(user_id, cursor:)`: 10 orders a page, newest first (`ORDER BY created_at DESC, id DESC`). Hot user 1 has 21,536 orders; cold user 100000 has 4.

## Pagination comparison

Median of 3 runs, measured 2026-12-27 after `VACUUM (INDEX_CLEANUP ON, ANALYZE) orders`. Re-run with `bin/rails runner script/index_lab_pagination.rb > tmp/pagination.md`; it prints the raw plans in the format of the [raw run files](#raw-runs-pagination).

Checked before measuring:
- `page_after(1)` returns the same ids as offset page 1.
- The cursor taken from the last row of offset page 1000 returns the same ids as offset page 1001.
- Walking every page by cursor returns all 21,536 orders in sort order.
- Two orders with the same `created_at` split correctly across a page boundary.

**Baseline: `(user_id)` only**

| Query | Plan | Rows read | Removed by filter | Sort keeps | Buffers | Median |
|---|---|---|---|---|---|---|
| Offset page 1 | Bitmap Heap Scan → top-N sort | 21,536 | 0 | 10 rows, 27 kB | 9,708 | 26.0 ms |
| Offset page 1000 (`OFFSET 9990`) | Bitmap Heap Scan → top-N sort | 21,536 | 0 | 10,000 rows, 2.9 MB | 9,708 | 41.5 ms |
| Cursor, first page | Bitmap Heap Scan → top-N sort | 21,536 | 0 | 10 rows, 27 kB | 9,708 | 29.8 ms |
| Cursor after row 10,000 | Bitmap Heap Scan → top-N sort | 21,536 | 10,000 (the cursor condition) | 10 rows, 27 kB | 9,708 | 26.8 ms |
| Cold user: offset page 1 | Bitmap Heap Scan → quicksort | 4 | 0 | 4 rows | 7 | 0.066 ms |
| Cold user: cursor, first page | Bitmap Heap Scan → quicksort | 4 | 0 | 4 rows | 7 | 0.069 ms |

What it shows:
- **Every hot-user query reads all 21,536 of the user's orders,** 9,689 table pages. The index finds the user's rows but doesn't hold them in `created_at` order, so Postgres must fetch them all and sort before it knows which 10 come first.
- **Deeper `OFFSET` costs more sort work:** the top-N sort keeps `OFFSET + LIMIT` rows, 10,000 rows (2.9 MB) on page 1000 instead of 10 (27 kB), and the query is about 1.6× slower.
- **The cursor doesn't help yet.** With only `(user_id)`, `(created_at, id) < (…)` is a Filter checked after each row is fetched, so it throws away 10,000 rows instead of skipping them. The win needs an index in the same order as the `ORDER BY`.
- **The cold user is fast either way;** 4 rows cost nothing to sort.

**With `(user_id, created_at DESC, id DESC)`** (`(user_id)` still there)

| Query | Plan | Rows read | Removed by filter | Sort keeps | Buffers | Median |
|---|---|---|---|---|---|---|
| Offset page 1 | **Index Scan**, no sort | 10 | 0 | none | 13 | **0.053 ms** |
| Offset page 1000 (planner's choice) | Bitmap Heap Scan on `(user_id)` → top-N sort | 21,536 | 0 | 10,000 rows, 2.9 MB | 9,708 | 29.6 ms |
| Offset page 1000, index path forced | Index Scan, no sort | 10,000 | 0 | none | 10,052 | 9.2 ms |
| Cursor, first page | **Index Scan**, no sort | 10 | 0 | none | 13 | **0.049 ms** |
| Cursor after row 10,000 | **Index Scan**, cursor in `Index Cond` | 10 | 0 | none | 13 | **0.052 ms** |
| Cold user: offset page 1 | Index Scan | 4 | 0 | none | 7 | 0.039 ms |
| Cold user: cursor, first page | Index Scan | 4 | 0 | none | 7 | 0.041 ms |

With `(user_id, created_at DESC, id DESC)`, added by `db/migrate/20261226172001_add_user_id_created_order_id_desc_index_to_orders.rb`:
- **The first page reads 10 entries and stops:** the index is already in `ORDER BY` order, so the `Limit` ends the scan after 10 rows. 13 buffers instead of 9,708; about **500× faster** (0.053 vs 26.0 ms).
- **The cursor page after row 10,000 costs the same as page 1:** `(created_at, id) < (…)` is now part of the `Index Cond`, so the scan *starts* at the cursor's position. 13 buffers, 0.052 ms.
- **Deep `OFFSET` still has to walk the skipped rows.** The forced index path reads 10,000 entries **and fetches each of the 10,000 rows from the table** before throwing them away: 10,052 buffers. `OFFSET` discards rows at the `Limit`, above the scan, so every skipped row costs a table page.
- **The planner didn't even pick the index for `OFFSET 9990`.** It estimated the 10,000 random table fetches as more expensive than the bitmap scan plus sort (estimated cost 19,642 vs about 12,000), but with everything in cache the forced index path was faster (9.2 vs 29.6 ms). That's the default `random_page_cost = 4`, which assumes random reads are 4× the cost of sequential ones, as on spinning disks. On SSDs or a fully cached database it's usually lowered to about 1.1. Not changed here.
- **Cursor vs offset at page 1001:** 0.052 ms vs 9.2–29.6 ms, and the gap grows with depth. A cursor page costs the same at any depth; an offset page grows with the offset.
- **Skipping only ids is cheap.** `SELECT id … OFFSET 9990` ran as an **Index Only Scan**: 10,000 entries in 53 buffers, 1.7 ms, `Heap Fetches: 0`. The cost of a deep `OFFSET` is mostly the table fetches, not the index walk. That's the idea behind a "deferred join": find the page's ids in the index, then fetch only those rows.
- **One index serves both directions.** `ORDER BY created_at ASC, id ASC` uses `Index Scan Backward` on the same index. A mixed order, `created_at DESC, id ASC`, gets an `Incremental Sort` (`Presorted Key: created_at`): the index still gives the `created_at` order, and Postgres only sorts rows that share a timestamp.
- `index_orders_on_user_id` was **redundant** (leftmost prefix of the new index). Dropped by `db/migrate/20261226172912_remove_redundant_user_id_index_from_orders.rb`. Tests pass (10 runs, 0 failures), and rollback restores the index. `OFFSET 9990` now does its bitmap scan on `orders_user_created_id_desc`: same plan, about the same cost (~33 ms).

**Final indexes: `(user_id)` dropped**

| Query | Plan | Rows read | Removed by filter | Sort keeps | Buffers | Median |
|---|---|---|---|---|---|---|
| Offset page 1 | **Index Scan**, no sort | 10 | 0 | none | 13 | **0.051 ms** |
| Offset page 1000 (`OFFSET 9990`) | Bitmap Heap Scan on `orders_user_created_id_desc` → top-N sort | 21,536 | 0 | 10,000 rows, 2.9 MB | 9,798 | 31.4 ms |
| Cold user: offset page 1 | Index Scan | 4 | 0 | none | 7 | 0.041 ms |

Tried and rejected: separate `(user_id)` and `(created_at, id)` indexes instead of the composite, in a transaction that was rolled back.

| Hot user 1 | Composite | Separate |
|---|---|---|
| Page 1 | 13 buffers, 0.05 ms | Index Scan Backward on `(created_at, id)`, Filter `user_id = 1`, 442 rows removed: 459 buffers, 0.4 ms |
| `OFFSET 9990` (planner's choice) | Bitmap + sort, ~9,800 buffers | Bitmap on `(user_id)` + sort: 9,710 buffers, 26 ms |
| `OFFSET 9990`, forced to walk `(created_at, id)` | | about 470,000 rows removed by filter: 482,059 buffers, 317 ms |

- `(created_at, id)` holds every user's orders mixed together, and `user_id` isn't in it, so walking it newest first means fetching each row and throwing away other users' rows. Page 1 looked fine only because user 1 has 2% of all orders. A user with a few dozen orders would scan a large part of the index to find 10.
- A `BitmapAnd` of two indexes combines their conditions, not their order, so it can't replace the sort either.
- Neither helps `OFFSET`: every skipped row still has to be produced and thrown away. Cursors and deferred joins are what help.
Measurement note: the first attempt returned identical numbers for all 3 runs, because the Rails query cache in `bin/rails runner` replayed the first result. These runs use `ActiveRecord::Base.uncached`. A rolled-back test insert also left 2 dead index entries, which plain `VACUUM` skipped (since PostgreSQL 14 it skips index cleanup when very few pages have dead rows); `INDEX_CLEANUP ON` removed them.

## Final pick: pagination

Applied by `db/migrate/20261226172001_add_user_id_created_order_id_desc_index_to_orders.rb` (add) and `db/migrate/20261226172912_remove_redundant_user_id_index_from_orders.rb` (drop).

- **Added `orders_user_created_id_desc`, `(user_id, created_at DESC, id DESC)`:** serves `page_by_offset` and `page_after`, in either direction. 39 MB.
- **Dropped `index_orders_on_user_id`:** the leftmost prefix of the new index. 9 MB, measured by re-creating it in a rolled-back transaction.
- **Cost:** +30 MB net. Each insert still updates 4 indexes, because one replaced the other. The new index is 4× bigger because every entry is unique: `(user_id)` repeats each key for every order of that user (10 on average over 98,991 users, 21,536 for user 1), and B-tree deduplication (PostgreSQL 13+) stores each repeated key once with a list of row ids. `(event_id)` was small (8 MB) for the same reason.
- **Which method when:** the cursor (`page_after`) costs 0.05 ms at any depth. `OFFSET` is as fast on early pages but costs ~30 ms by page 1000, so it only suits short lists that need page numbers.

Indexes on `orders` now: pkey 21 MB, `(event_id, created_at)` 30 MB, covering 35 MB, `orders_user_created_id_desc` 39 MB. That's 125 MB of indexes on an 89 MB table.

## Raw runs: pagination

All in [index-lab/pagination.md](index-lab/pagination.md): hot user 1 and cold user 100000, 3 runs each.

- [1. Baseline: `(user_id)`](index-lab/pagination.md#base-line)
- [2. With `(user_id, created_at DESC, id DESC)`](index-lab/pagination.md#added-index-user_id-created_at-desc-id-desc)
- [3. Final indexes: `(user_id)` dropped](index-lab/pagination.md#final-indexes-page-by-offset)
