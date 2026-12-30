# Sales report: time zones

`GET /events/:event_id/sales_report?time_zone=Asia/Ho_Chi_Minh` calls `Order.daily_revenue(event_id, time_zone:)`: paid revenue per local day for the last 30 days. Without `time_zone` it uses the event's own `time_zone`.

## Turning `created_at` into a local day

Rails stores `created_at` as UTC in a `timestamp without time zone` column. Getting the local day takes two conversions:

```sql
DATE((orders.created_at AT TIME ZONE 'UTC') AT TIME ZONE 'Asia/Ho_Chi_Minh')
```

- **`AT TIME ZONE 'UTC'`** on a timestamp without a zone means "this value is UTC" and gives a `timestamptz`.
- **`AT TIME ZONE 'Asia/Ho_Chi_Minh'`** on that `timestamptz` gives the wall-clock time in Vietnam.
- **Using only one** (`created_at AT TIME ZONE 'Asia/Ho_Chi_Minh'`) reads the UTC value as if it were Vietnam time and shifts it the **wrong way**: 7 hours back instead of forward.

Checked in Postgres on 2026-12-28, for an order at `2026-12-26 20:00` UTC:
- Both conversions: `2026-12-27 03:00`, the Vietnam time.
- Only the second one: `2026-12-26 13:00`, 7 hours back.

## One zone for the whole report

Three parts decide which day an order belongs to, and all three must use the requested zone:

| Part | In `daily_revenue` | If it used UTC instead |
|---|---|---|
| Window start | `(Time.current.in_time_zone(time_zone) - since.days).beginning_of_day` | Orders just after local midnight on the first day fall outside the window |
| Day spine | `generate_series` over `start_date.to_date..end_date.to_date`, local dates | The list of days is off by one day at one end |
| Day of each order | `DATE((created_at AT TIME ZONE 'UTC') AT TIME ZONE ?)` | Orders near midnight land on the day before or after |

The `WHERE created_at BETWEEN …` range needs no conversion: Rails turns the local `start_date`/`end_date` into UTC itself.

## Accepting the zone

- **`ActiveSupport::TimeZone[params[:time_zone]]`** accepts Rails names (`"Hanoi"`) and IANA names (`"Asia/Ho_Chi_Minh"`), and returns `nil` for anything else, so the controller answers **400** when it's `nil`.
- **`time_zone.tzinfo.name`** is the IANA name, which Postgres understands.
  - A Rails name maps to a single IANA zone that isn't always the obvious one: `"Hanoi"` maps to `Asia/Bangkok`. That gives the same +7 offset today, but it's a different zone, so clients should send `Asia/Ho_Chi_Minh`. It goes into the SQL through `sanitize_sql_array`, so user input never ends up in the SQL text unescaped.

## Days with clock changes

Vietnam has no daylight saving time; its offset is always +7. For a zone like `America/New_York`, the day the clocks change is 23 or 25 hours long:
- `generate_series` over `::date` steps by calendar day, not 24-hour blocks, so the spine has no gaps or repeated days.
- Postgres applies the offset in effect at each order's own time.

Not covered by a test yet.

## Tests

In `test/controllers/events_controller_test.rb`, with "now" pinned to 2026-12-28 12:00 UTC (19:00 in Vietnam):
- **"buckets orders by day in the requested time zone":** three orders around times where the UTC and Vietnam days differ:
  - **12-26 20:00 UTC** is 12-27 03:00 in Vietnam: it lands on `"2026-12-27"`, not `"2026-12-26"`.
  - **11-27 18:00 UTC** is 11-28 01:00 in Vietnam: it counts, inside the Vietnam window, which opens at 11-27 17:00 UTC.
  - **11-27 16:00 UTC** is 11-27 23:00 in Vietnam: it doesn't count, and there's no `"2026-11-27"` key.
- **"unknown time zone":** `Mars/Olympus_Mons` gives 400.
- **"without time_zone the report uses the event's time zone":** the same three times on an `Asia/Ho_Chi_Minh` event land on the Vietnam days without the param, and `time_zone=UTC` overrides it.
