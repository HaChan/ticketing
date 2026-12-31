# Agent guide

Follow the `rails-ruby-guide` skill. This file wins where the two disagree.

## Where this app differs from the guide

- **Tests are Minitest, not RSpec.** Endpoint tests are `ActionDispatch::IntegrationTest` in `test/controllers/`, one file per controller, flat `test "behaviour"` blocks. Operation tests go in `test/businesses/`. Translate the guide's RSpec rules to Minitest; don't add RSpec.
- **Factories, not fixtures.** Create rows with factory_bot (`create(:event)`, `create(:user, :organizer)`), one file per model in `test/factories/`. Pass only the attributes the test asserts on; use a trait for a named state and a sequence for unique keys. No Faker. Bulk rows use `insert_all`. Tests that use threads set `self.use_transactional_tests = false` and clean up in `teardown`.
- **Operations live in `app/businesses/`** and are called as `PurchaseTicket.(...)`, not `.call(...)`. Use one only for work beyond the database, or for interactions across several models. Logic that touches one model, even with a transaction or conditional SQL, is a method on that model (`event.update_details(...)`).
- **The error format is the API contract; keep it.** Errors are `{ error: "snake_case_code" }` (e.g. `sold_out`, `invalid_cursor`) or a bare status with `head`. Don't switch to `{ errors: [...] }`.
- **JSON is rendered inline with `render json:`.** No jbuilder.
- **Auth:** controllers that need a login (`Authorization: Bearer <token>`) inherit `AuthenticatedController`; public ones inherit `ApplicationController`. A mixed controller inherits `AuthenticatedController` and skips `require_authentication` for its public actions. Read the user with `current_user`, and check roles with the `User` role enum (`current_user.organizer?`), not by comparing `role` strings. `POST /orders` takes the user from the session; `GET /users/:user_id/orders` still takes `user_id` from the path until FR-ORD-6.
- The specs are in `docs/srs.md`.

## Commands

- Tests: `bin/rails test` (or one file: `bin/rails test test/controllers/orders_controller_test.rb`)
- Lint: `bin/rubocop <changed files>`
