# README

This README would normally document whatever steps are necessary to get the
application up and running.

Things you may want to cover:

* Ruby version

* System dependencies

* Configuration

* Database creation

* Database initialization

* How to run the test suite

* Services (job queues, cache servers, search engines, etc.)

* Deployment instructions

* ...

## Index lab demo

Two read endpoints over 1M seeded orders, each backed by an index chosen by measurement. Numbers, plans and the reasoning are in [docs/index-lab.md](docs/index-lab.md).

| Endpoint | What it returns | Index |
|---|---|---|
| `GET /events/:id/sales_report?time_zone=` | Paid revenue per day for the last 30 days, every day present (0 when no sales), bucketed by local day in `time_zone` (IANA or Rails name, default the event's `time_zone`). Only the event's organizer (Bearer token): 401 without a valid token, 404 for an unknown event or one that isn't yours, 400 unknown zone. | `orders_paid_event_created_cov`: `(event_id, created_at) INCLUDE (amount_cents) WHERE status = 'paid'`, an Index Only Scan |
| `GET /orders?cursor=&per=` | The signed-in user's orders (Bearer token), newest first, `per` 1–100 (default 10), and a signed `next_cursor` (`null` on the last page). 401 without a valid token, 400 for a bad cursor or `per`. | `orders_user_created_id_desc`: `(user_id, created_at DESC, id DESC)`, the cursor goes into the Index Cond |

### Run it

Needs PostgreSQL, `curl` and `jq`, and a `.env` with `DATABASE_HOST`, `DATABASE_USER` and `DATABASE_PASS`.

```sh
bin/rails db:prepare
bin/rails lab:seed
bin/rails runner 'ActiveRecord::Base.connection.execute("VACUUM (ANALYZE) orders")'
bin/rails server
```

Then, in a second terminal:

```sh
script/demo_index_lab.sh
```

- `lab:seed` wipes events and orders, then inserts 1,000 events and 1M skewed orders: event 1 and user 1 are hot, event 1000 is cold. Development only.
- `VACUUM` marks the pages all-visible, so the sales report runs as an Index Only Scan with `Heap Fetches: 0`. Without it, the first runs read table pages until autovacuum catches up.
- `script/demo_index_lab.sh` signs in as `lab-organizer@example.com` (it creates a session with `bin/rails runner`, and a second one for user 1 to page that user's orders), calls both endpoints with timings, walks the cursor to row 10,000, sends a tampered cursor, then prints the query plans (`script/demo_index_lab_plans.rb`), including `OFFSET` page 1001 for comparison. Set `BASE_URL` if the server isn't on `localhost:3000`.

The pagination measurements can be re-run with `bin/rails runner script/index_lab_pagination.rb`.
