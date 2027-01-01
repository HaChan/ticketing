# Order refunds (FR-ORD-5)

A paid order is refunded through the payment gateway in three places:
- the buyer's `POST /orders/:id/refund`;
- `CancelEventOrdersJob`, when an organizer cancels an event;
- `FinishStuckRefundsJob`, a recovery sweep that runs every 5 minutes.

All three go through `RefundOrder`.

## The refund marker

`refund_started_at` records that a refund has been promised. `RefundOrder` stamps it before calling the gateway. `Order.start_refunds` stamps only orders that have no stamp yet, so the first stamp is kept. An order with a stamp is always refundable, even after the event starts. This way, a refund started before the event always finishes.

`Event#cancel!` stamps the event's paid orders in the same transaction as the cancel, when the event hasn't started. The refund decision is made at cancel time, because `CancelEventOrdersJob` may run after the event starts: queue lag, or a retry after a failed first attempt. Paid orders of an event that had already started when it was cancelled get no stamp and stay `paid`. Organizers refund those by hand, outside this version.

## The gateway contract

`PaymentGateway.client.refund(payment_ref)` refunds the whole charge at most once per `payment_ref`. A repeated or concurrent call for the same ref succeeds without moving money again. A real adapter sends the ref as the idempotency key.
- **`Declined`** is permanent. The reason is stored in `refund_error`, and the order is never retried automatically.
- **`Unavailable`** is transient, and the refund may or may not have happened.

The marker, the sweep and concurrent refunds are safe only because of this contract.

## The sweep

`FinishStuckRefundsJob` finishes paid orders that were stamped more than 15 minutes ago and have no `refund_error`. These are refunds that a crash or a gateway outage interrupted.
- It tries each order on its own. An `Unavailable` doesn't stop the run, so one unreachable order can't block the rest.
- After the loop, it raises `Unavailable` once if any order hit it, so `retry_on` retries the job.

Shortcuts:
- It loads every stuck order at once. Batch on `refund_started_at` if a backlog ever gets big.
- The query has no dedicated index. Only this background job runs it, so its speed isn't user-facing. Add a partial index on `orders(refund_started_at) WHERE status = 'paid' AND refund_started_at IS NOT NULL` if the job's run time ever matters.
