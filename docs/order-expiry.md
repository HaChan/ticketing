# Order expiry (FR-ORD-4)

`ExpireOrdersJob` runs every minute (`config/recurring.yml`). It expires `pending` orders whose `expires_at` has passed and puts their tickets back. It works in batches, with one transaction per batch, until nothing is left that it can lock.

## Lock order

Each batch locks the events first (`FOR NO KEY UPDATE`), then their due orders (`FOR UPDATE`). This is the order `Order#release` and `Order#mark_paid` use. The opposite order deadlocks against a concurrent pay or cancel.

## SKIP LOCKED

Both locks use `SKIP LOCKED`, so a run never waits:
- Two concurrent runs split the work instead of blocking each other.
- A pay in progress holds its event. The run skips that event's orders, and the pay wins.

A busy event can be skipped for a few runs. Its holds are never lost, because the next run that finds the event free expires them.

## No index

The due-order query has no dedicated index. Only this background job runs it, once a minute, so its speed isn't user-facing. Add a partial index on `orders(expires_at) WHERE status = 'pending'` if the job's run time ever matters.
