# AI features

Two LLM features built on the existing data, run as production code:
- background jobs;
- retries, split into retryable and fatal errors;
- a rate limit;
- a daily cost cap;
- deterministic tests and live evals.

This builds on the service in [srs.md](srs.md) (milestones M4 and M5). Users come from the session, never from the URL.

## Provider and library

- **Provider:** DeepSeek, model `deepseek-flash`, with thinking off (cheaper, faster). Checked against the DeepSeek docs on 2026-12-29.
- **Library:** `ruby_llm` 2.3.0, which has a native DeepSeek provider.
- **Config:** `config/initializers/ruby_llm.rb`:
  - `deepseek_api_key` from `DEEPSEEK_API_KEY` in `.env`;
  - `default_model = "deepseek-flash"`;
  - `max_retries = 0`, so the ActiveJob `retry_on` is the only retry layer;
  - `request_timeout = 60`.

What `ruby_llm` does for us:
- it maps each HTTP status to an error class;
- it runs the tool loop, and `with_tool_options(rounds:, cost:)` caps it;
- `with_schema(validate:, retries:)` gives JSON output with our own validation;
- it reports the tokens and the cost of every call;
- `RubyLLM::TestHelper` lets tests script the replies, with no network.

## Shared pieces

### Errors

- **Retryable**, so the job is retried:
  - `RubyLLM::RateLimitError` (429);
  - `RubyLLM::ServerError` (500);
  - `RubyLLM::ServiceUnavailableError` (503);
  - `RubyLLM::OverloadedError`;
  - `RubyLLM::ConnectionError` (timeouts, dropped connections).
- **Fatal**, so the request is marked failed and not retried:
  - `RubyLLM::UnauthorizedError` (401);
  - `RubyLLM::PaymentRequiredError` (402);
  - `RubyLLM::BadRequestError` (400 and 422);
  - `RubyLLM::ContextLengthExceededError`;
  - `RubyLLM::OutputValidationError`;
  - `RubyLLM::ToolRoundLimitError`;
  - `RubyLLM::CostLimitError`;
  - `Llm::BudgetExceeded`.

### `ai_requests` table

There is one row per user request, shared by both features. Columns:
- `kind` (`sales_summary` / `order_question`), `user_id`, `event_id`;
- `input` (jsonb), `status` (`pending` / `done` / `failed`), `output` (jsonb), `error`;
- `input_tokens`, `output_tokens`, `cost_microusd` (bigint);
- timestamps.

### Cost

- `chat.cost.total` covers every call a request made, retries included.
- The `ruby_llm` registry has DeepSeek's off-peak prices ($0.15 / $0.60 per million tokens), and peak hours cost twice that. So we store `(chat.cost.total * 2 * 1_000_000).ceil` micro-dollars, which overestimates slightly. That is the safe direction.
- **`Llm::Budget`**, checked before each request:
  - It sums today's `cost_microusd` (UTC).
  - If the total is at or over `LLM_DAILY_BUDGET_USD` (default $1), it raises `Llm::BudgetExceeded`.
  - Known gap: two concurrent requests can both pass the check, so the cap can be exceeded by about one request.
- **Per-request cap:** `with_tool_options(cost: 0.01)` stops a runaway tool loop.

### Jobs

- `retry_on` the retryable errors, with `wait: :polynomially_longer, attempts: 5`.
- Fatal errors, a blown budget and exhausted retries all set the request to `failed`, with an error message.

### Endpoints

- **Rate limit:** Rails 8's `rate_limit to: 5, within: 1.minute, by: -> { Current.user.id }` on each create endpoint, which returns 429.
- **Polling:** create endpoints return `202 {id, status}`, and `GET /ai_requests/:id` returns the status and the output, or 404 if the request isn't the current user's.

## Feature 1: Sales report summary

- **Endpoint:** `POST /events/:event_id/sales_report/summary?time_zone=&since=`, for the event's organizer only. It returns 404 or 400 under the same rules as `sales_report`.
- **Input:** the `daily_revenue` hash, plus facts computed in Ruby:
  - the total;
  - the best day;
  - the number of days with no sales;
  - the average per day.
- **Cache:** if a `done` summary exists for the same event and time zone with the same input digest, return it without calling the LLM.
- **Output:** `with_schema` with `{summary: string, best_day: string, total_cents: integer}`.
- **Validation** (the `validate:` lambda, `retries: 1`):
  - `best_day` and `total_cents` must equal the computed facts;
  - every number in `summary` must be in the allowed set: the day totals, the total, the average and the count of days with no sales.

  This is the check that catches made-up numbers. If a retried answer still fails, `ruby_llm` raises `OutputValidationError` and the request is marked failed.

## Feature 2: Order support assistant

- **Endpoint:** `POST /assistant` with `{question}`, for the signed-in buyer.
- **Tools:** `RubyLLM::Tool` subclasses, passed as **instances** built with `Current.user`. The model's arguments never choose the user.
  - `ListOrders(status:, limit:)` returns at most 10 orders, using `page_after`.
  - `GetOrder(order_id:)` returns "not found" unless the order belongs to this user.
  - `GetEvent(event_id:)` returns the name and `tickets_remaining`.
- **Loop:** `with_tool_options(rounds: 4, cost: 0.01)`. A turn over either limit raises an error, and the request is marked failed.
- **Bad tool arguments:** `ruby_llm` sends a tool error back to the model, so the loop goes on.
- **Safety:**
  - The question goes in the user message, and tool results go in tool messages.
  - The instructions limit answers to this user's orders and events, and anything else gets a polite refusal.

## Tests

The tests use `RubyLLM::TestHelper`, with `prevent_stray_requests` so nothing reaches the network.

- **Budget:**
  - a request is blocked once today's total reaches the cap;
  - yesterday's spend doesn't count.
- **Summary job:**
  - success saves the output, the tokens and the cost;
  - a cache hit makes no LLM call (`assert_llm_requests 0`);
  - an invented number is sent back once, then the request fails;
  - `RateLimitError` is retried, and `UnauthorizedError` marks the request failed.
- **Assistant job:**
  - `stub_replies tool_call(:get_order, order_id: 1), "..."` runs the tool and saves the answer;
  - `get_order` on another user's order returns "not found";
  - the round limit marks the request failed.
- **Controllers:**
  - 202 on create;
  - 404 and 400 cases;
  - the 6th request in a minute gets 429;
  - polling shows `done` and `failed`.

## Live evals (not in CI)

`bin/rails ai:eval` runs about 8 fixed cases against the real API and grades them with code, not with another LLM:
- the numbers in a summary are all allowed;
- the assistant calls the right tool;
- the assistant never shows another user's order;
- the assistant refuses an off-topic question.

It prints pass/fail and the total cost.

## Plan

- **M4:** gem and config, the `ai_requests` table, the budget, and Feature 1 with its tests.
- **M5:** Feature 2, its tests, and `ai:eval`.

## Out of scope

- Streaming.
- Thinking mode.
- Per-user budgets.
- Persisting chats with `acts_as_chat`.
