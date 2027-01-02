# Ticketing: software requirements

## 1. Purpose

This document turns `ticketing` from an index-lab demo into a working ticket-selling service with two AI features. It is the source of truth for the build. Each requirement has an ID (`FR-…`, `NFR-…`), so commits, tests and reviews can refer to it.

The AI features are specified in [ai-features.md](ai-features.md). Section 7 lists what changes there once auth exists.

## 2. Baseline: what exists today

- **Stack:**
  - Rails 8.1, API-only, PostgreSQL;
  - Solid Queue, Solid Cache and Solid Cable;
  - Minitest, and CI in `.github/workflows/ci.yml`;
  - Kamal config with placeholder values.
- **Data:**
  - `events` (`name`, `tickets_remaining`);
  - `orders` (`event_id`, a bare `user_id` with no users table, `status` of `pending` / `paid` / `refunded`, `amount_cents`);
  - `order_keys` (idempotency records).
- **`POST /orders`:**
  - takes an `Idempotency-Key` header;
  - a replayed key gets the stored response; the same key with a different body gets 422;
  - `PurchaseTicket` does a race-safe conditional decrement of `tickets_remaining`, and returns 409 `sold_out` when there are none left.
- **`GET /users/:user_id/orders`:** cursor pagination, with a signed cursor and microsecond precision.
- **`GET /events/:id/sales_report`:** paid revenue per day, zero-filled, in a requested time zone.
- **Index lab:** `docs/index-lab.md`, `lab:seed` (development only, truncates the tables), and the demo scripts in `script/`.

Gaps this document closes:
- There are no users, auth or roles, so any caller can act as any `user_id`.
- Events can't be managed; there is no price, date or venue.
- Orders are created already `paid` with `amount_cents = 0`. There is no payment, cancellation, refund or expiry.
- Nothing is deployed.

**Must keep working:** every existing test, the idempotency and race guarantees, the index lab numbers and demo, and `lab:seed`. The seed must also create the `users` rows its orders point to (FR-DATA-3).

## 3. Users and roles

- **Guest:** can sign up, log in, and list and view published events.
- **Buyer:** a guest's rights, plus placing, paying, cancelling and refunding their own orders, listing their orders, and using the order assistant.
- **Organizer:** a buyer's rights, plus creating and managing their own events and seeing those events' sales report and AI summary.

A user has exactly one role, `buyer` or `organizer`, chosen at sign-up. There is no admin role (see section 10).

## 4. Data model

- **`users`:**
  - `email`, stored lowercase: the model normalizes it, a check constraint enforces `email = lower(email)`, and a plain unique index on `email` makes it unique case-insensitively, with lookups that can use the index;
  - `password_digest` (`has_secure_password`);
  - `role` (`buyer` / `organizer`, with a check constraint);
  - `time_zone` (a valid IANA name, default `UTC`);
  - timestamps.
- **`sessions`:**
  - `user_id`;
  - `token_digest` (SHA-256 of the token, unique). The plain token is returned once, at sign-up or login, and never stored, so a database leak doesn't hand out working tokens;
  - `ip_address`, `user_agent`;
  - timestamps.
- **`events`, added columns:**
  - `organizer_id` (FK to `users`);
  - `description`;
  - `venue`;
  - `starts_at`;
  - `time_zone`;
  - `price_cents` (bigint, at least 0);
  - `capacity` (at least 1);
  - `status` (`draft` / `published` / `cancelled`, with a check constraint);
  - a check that `tickets_remaining` stays between 0 and `capacity`.
- **`orders`, added columns:**
  - `quantity` (1–10, with a check constraint);
  - `amount_cents` = `price_cents × quantity`, snapshotted at creation, so price changes don't rewrite history;
  - `expires_at`, `paid_at`, `cancelled_at`, `refunded_at`;
  - `payment_ref`;
  - a `user_id` foreign key to `users`.

  The status set becomes `pending`, `paid`, `cancelled`, `expired` and `refunded`.
- **`ai_requests`:** as specified in ai-features.md.

Data requirements:
- **FR-DATA-1:** Every invariant is enforced in the database (check constraints, foreign keys, unique indexes), not only in model validations.
- **FR-DATA-2:** Migrations are additive and reversible. Existing rows get valid defaults, and committed migrations are never edited.
- **FR-DATA-3:** `lab:seed` also creates the `users` and organizers its data references. It stays development-only, and the index lab results still reproduce.

## 5. Functional requirements

### Auth

- **FR-AUTH-1:** `POST /signup` with `{email, password, role}` returns 201 and `{token, user}`.
  - The password must be at least 12 characters.
  - A taken email returns 422.
- **FR-AUTH-2:** `POST /session` with `{email, password}` returns 201 and `{token}`.
  - Wrong credentials return 401 with a generic message that doesn't reveal whether the email exists.
- **FR-AUTH-3:** Authenticated requests send `Authorization: Bearer <token>`.
  - A missing, unknown or expired token returns 401. Sessions expire 30 days after they are created, so there's no write on every request.
  - `DELETE /session` revokes the current token.
- **FR-AUTH-4:** `GET /me` returns the current user.
- **FR-AUTH-5:** `rate_limit` on `POST /session` and `POST /signup`: 10 requests per 3 minutes per IP, otherwise 429.
- **FR-AUTH-6:** Authorization:
  - Buyers may only touch their own orders.
  - Organizers may only touch their own events.
  - Another user's record returns 404, not 403, so its id isn't revealed. A wrong role on an action that names no record (a buyer calling `POST /events`) returns 403 `forbidden`.

### Events

- **FR-EV-1:** An organizer can create events, which start as `draft`. Fields: `name`, `description`, `venue`, `starts_at` (in the future), `time_zone`, `price_cents`, `capacity`.
  - Creating an event sets `tickets_remaining = capacity`.
- **FR-EV-2:** An organizer can edit their own event.
  - Lowering `capacity` below the number of tickets already sold returns 422.
  - Changing `price_cents` doesn't change existing orders.
- **FR-EV-3:** An organizer can publish a draft and cancel a published event.
  - Cancelling refunds every paid order and cancels every pending one, using the same code as FR-ORD-5. This runs in a background job, so a big event doesn't block the request.
- **FR-EV-4:** `GET /events` lists published events with `starts_at` in the future, ordered by `starts_at` and then `id`, with cursor pagination reusing the orders cursor approach. It is public.
- **FR-EV-5:** `GET /events/:id` is public for published events. It returns 404 for a draft, unless the caller is its organizer.
- **FR-EV-6:** `GET /organizer/events` lists the organizer's own events in every status, each with `tickets_sold` and `revenue_cents`.
- **FR-EV-7:** The sales report (existing) becomes organizer-only, for their own events. `time_zone` defaults to the event's time zone.

### Orders

- **FR-ORD-1:** `POST /orders` with `{event_id, quantity}` and an `Idempotency-Key` header.
  - It creates a `pending` order with an amount snapshot and `expires_at = now + 15 minutes`, and holds the tickets (conditional decrement by `quantity`).
  - The user comes from the session; any `user_id` in the body is ignored.
  - Error cases:
    - sold out, or not enough tickets left: 409;
    - event not published or already started: 422;
    - quantity outside 1–10: 422.
  - All existing idempotency behaviour is kept. Idempotency keys are scoped to the session's user.
  - `rate_limit to: 10, within: 1.minute, by: -> { Current.user.id }` returns 429 `rate_limited`, so a bot can't hold an event's tickets with repeated orders. Declare it after `require_authentication`, so `Current.user` is set. A replay with the same `Idempotency-Key` still counts toward the limit.
- **FR-ORD-2:** `POST /orders/:id/pay` with `{payment_token}` goes through a `PaymentGateway` adapter.
  - The only implementation is `PaymentGateway::Fake`: `tok_ok` succeeds, `tok_declined` returns 402, and `tok_error` raises a retryable error that returns 503.
  - Success sets `paid`, `paid_at` and `payment_ref`.
  - Paying an order that is already paid returns 200 with the same body.
  - Paying a cancelled or expired order returns 409.
  - The status changes with a conditional update (`WHERE status = 'pending'`), so a pay that races an expiry can't both win.
- **FR-ORD-3:** `POST /orders/:id/cancel` works on `pending` orders only. It sets `cancelled` and puts the tickets back, in one transaction.
- **FR-ORD-4:** A recurring Solid Queue job, every minute, expires `pending` orders past `expires_at` and puts their tickets back.
  - It works in batches, using `FOR UPDATE SKIP LOCKED`.
  - It is idempotent and safe to run twice at the same time.
- **FR-ORD-5:** `POST /orders/:id/refund` works on `paid` orders, before the event starts.
  - It calls the gateway's refund, then sets `refunded` and `refunded_at` and puts the tickets back.
  - Refunding an order that is already refunded returns 200 with the same body.
- **FR-ORD-6:** `GET /orders` lists the current user's orders, with the existing cursor pagination and the URL's `user_id` removed. `GET /orders/:id` shows one order.
- **FR-ORD-7:** The sales report and `tickets_sold` count `paid` orders only.

### AI features

- **FR-AI-1:** The sales report summary, for organizers, on their own events. See ai-features.md, Feature 1.
- **FR-AI-2:** The order support assistant, for buyers, on their own orders. See ai-features.md, Feature 2.

### Operations

- **FR-OPS-1:** `GET /up` (existing).
- **FR-OPS-2:** `bin/rails db:seed` creates a small demo dataset:
  - 2 organizers and 3 buyers, with known demo passwords printed by the seed;
  - 5 events in a mix of statuses;
  - orders in every status.

  It is safe to run more than once.

## 6. Non-functional requirements

- **NFR-SEC-1:** Secrets (`DEEPSEEK_API_KEY`, `RAILS_MASTER_KEY`, the database password) come from the environment or Rails credentials, never from the repo. `.env` stays git-ignored.
- **NFR-SEC-2:** Strong parameters on every write. No mass-assignment of `role`, `organizer_id`, `user_id`, `status` or the amount.
- **NFR-SEC-3:** Brakeman and `bundler-audit` (or the CI's existing scanners) run clean in CI.
- **NFR-REL-1:** Every inventory change (hold, release, cancel, expire, refund) is one conditional SQL update inside a transaction. `tickets_remaining` can never go below 0 or above `capacity`.
- **NFR-REL-2:** Every state-changing endpoint that moves money or stock is either idempotent (`pay`, `refund`, `cancel`) or idempotency-keyed (`POST /orders`). `POST /events` takes no key, because a duplicate is a private draft and harmless.
- **NFR-REL-3:** Jobs retry transient errors with backoff. A permanent error marks the record as failed, with a reason, and is never retried silently forever.
- **NFR-PERF-1:** List endpoints use keyset pagination. There is no `OFFSET` on user-facing lists.
- **NFR-PERF-2:** No N+1 queries on list endpoints, checked with `strict_loading` or a query-count test.
- **NFR-PERF-3:** New hot queries behind an endpoint (event list, organizer events) each have an index, and `EXPLAIN` is checked in the PR. The index lab's conventions apply. Queries only a job runs (the expiry scan, the AI budget sum) get no index: a background job can afford the scan, and an index costs every write to its table.
- **NFR-OBS-1:**
  - Request ids in the logs.
  - Jobs log their outcome.
  - AI requests store their tokens, cost and error.
- **NFR-TEST-1:**
  - Every FR has at least one test.
  - Race-sensitive paths (hold, pay vs expire, concurrent expiry) have a concurrency test in the style of the existing race test.
  - The suite stays green in CI.
  - Rate-limit tests (FR-AUTH-5, the AI endpoints) need a real counter store. `config/environments/test.rb` uses `:null_store`, and `NullStore#increment` returns `nil`, so `rate_limit` never triggers. See section 12 for the fix, and check that each test fails when the limit is removed.
- **NFR-API-1:**
  - JSON only.
  - Errors are `{error: "<snake_case_code>"}` with the right status.
  - Times are UTC ISO 8601 with microseconds.
  - Money is integer cents.

## 7. Changes to ai-features.md once auth exists

- The user comes from the session, never the URL:
  - `POST /events/:id/sales_report/summary` needs the event's organizer;
  - `POST /assistant` (instead of `/users/:user_id/assistant`) uses the current buyer.
- `rate_limit` is keyed by `Current.user.id`, not by IP.
- `GET /ai_requests/:id` returns 404 unless the request belongs to the current user.
- The assistant's tools are built with `Current.user`, and `ListOrders` / `GetOrder` reuse FR-ORD-6's scoping.

## 8. Deployment

- **FR-DEP-1:** The service is reachable at a public HTTPS URL, and the README has a step-by-step deploy guide.
- **FR-DEP-2:** Production runs migrations on deploy, runs Solid Queue (the recurring jobs included), and starts with an empty database plus `db:seed`.
- **FR-DEP-3:** `lab:seed` refuses to run outside development (as it does now).
- **Open decision (owner):** the host.
  - **Kamal to a small VPS:** already configured, and you need a server, a registry and a domain.
  - **A managed platform:** less setup, but platform-specific config.

  Decide before milestone M6.

## 9. Milestones

Each milestone ends green in CI and is committed on its own.

- **M1, users and auth:** the users and sessions tables, FR-AUTH-1 to 5, `Current.user`, and the 401 tests. Controllers that need a login inherit `AuthenticatedController`; the existing orders and events endpoints stay on `ApplicationController` (public) until M2 and M3 move them over. FR-AUTH-6 has no M1 endpoint to apply to (no M1 endpoint takes another user's record id), so its rules land with the endpoints they guard, below.
- **M2, events:** the columns and constraints, FR-EV-1 to 7, the `lab:seed` update, and `db:seed`. FR-AUTH-6's organizer half: each organizer endpoint looks the event up through `Current.user` and answers 404 for another organizer's event, with a test per endpoint.
- **M3, order lifecycle:** FR-ORD-1 to 7, `PaymentGateway::Fake`, the expiry job, and the race tests. FR-AUTH-6's buyer half: orders move behind `AuthenticatedController`, every order lookup goes through `Current.user`, and another buyer's order answers 404, with a test per endpoint.
- **M4, AI feature 1:** the sales report summary (ai-features.md, Day 1 scope, with section 7's changes).
- **M5, AI feature 2:** the assistant and `ai:eval`.
- **M6, deploy:** FR-DEP-1 to 3 and the README.
- **M7, optional FE:** a separate decision (section 10).

## 10. Out of scope (for now)

- **A frontend.** It is planned for later: either Rails views in this app (which means leaving API-only mode) or a separate SPA calling the API with bearer tokens. Decide at M7.
- Real payments, emails, password reset, admin tools, seat maps, multiple ticket types, multiple currencies, and per-user AI budgets.

## 11. Open questions

1. **Hold time:** 15 minutes, or configurable per event?
2. **Refunds:** allowed up to the event start, or up to a cutoff before it?
3. **Cancelled events:** should their published listing stay visible?

## 12. Implementation notes

- **Authenticated base controller:** `AuthenticatedController < ApplicationController` has `before_action :require_authentication`, which sets `Current.session`. Controllers that need a login inherit it; public controllers inherit `ApplicationController` directly. A controller that mixes both (`SessionsController`: public login, authenticated logout) inherits `AuthenticatedController` and calls `skip_before_action :require_authentication, only:` for its public actions, so a new action is closed unless opened.
- **Bearer tokens in API-only mode:** use `authenticate_with_http_token`. `ActionController::API` doesn't include it, so add `include ActionController::HttpAuthentication::Token::ControllerMethods` to `AuthenticatedController`.
- **Login:** `User.authenticate_by(email:, password:)` runs in the same time whether or not the email exists, and applies the email normalization.
- **Taken email:** rely on the unique index. Rescue `RecordNotUnique` outside the transaction and return 422 `email_taken`. No `uniqueness` validation, so there is only one path.
- **Rate-limit store in tests:** `rate_limit` reads its store (`cache_store`) once, when the controller class loads, so swapping the store inside a test has no effect. Set `config.action_controller.cache_store = :memory_store` in `config/environments/test.rb`; `Rails.cache` stays `:null_store`. Clear `ApplicationController.cache_store` in test setup, so counters don't leak between tests.
