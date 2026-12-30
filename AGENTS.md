# Agent guide

Follow the `rails-ruby-guide` skill. This file wins where the two disagree.

## Where this app differs from the guide

- **Tests are Minitest, not RSpec.** Endpoint tests are `ActionDispatch::IntegrationTest` in `test/controllers/`, one file per controller, flat `test "behaviour"` blocks. Operation tests go in `test/businesses/`. Translate the guide's RSpec rules to Minitest; don't add RSpec.
- **No fixtures or factories.** Create rows inline with `Event.create!` / `Order.create!`. Tests that use threads set `self.use_transactional_tests = false` and clean up in `teardown`.
- **Operations live in `app/businesses/`** and are called as `PurchaseTicket.(...)`, not `.call(...)`.
- **The error format is the API contract; keep it.** Errors are `{ error: "snake_case_code" }` (e.g. `sold_out`, `invalid_cursor`) or a bare status with `head`. Don't switch to `{ errors: [...] }`.
- **JSON is rendered inline with `render json:`.** No jbuilder.
- **Auth:** controllers that need a login (`Authorization: Bearer <token>`) inherit `AuthenticatedController`; public ones inherit `ApplicationController`. A mixed controller inherits `AuthenticatedController` and skips `require_authentication` for its public actions. Orders still take `user_id` from params or the path until M3.
- The specs are in `docs/srs.md`.

## Commands

- Tests: `bin/rails test` (or one file: `bin/rails test test/controllers/orders_controller_test.rb`)
- Lint: `bin/rubocop <changed files>`
