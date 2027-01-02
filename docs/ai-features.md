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

- **Endpoint:** `POST /events/:id/sales_report/summary?time_zone=&since=`, for the event's organizer only. It returns 404 or 400 under the same rules as `sales_report`.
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

### As built (M4)

Where the build differs from the text above, or settles what it left open:

- **Config:** the initializer also sets `config.deepseek_protocol = :responses`. DeepSeek's default, Chat Completions, raises `ArgumentError` whenever a schema is set.
- **`since`:** a whole number of days, 1–90, default 30; anything else (`0`, `91`, `1.5`, `0x1f`) gets 400 `{error: "invalid_since"}`. The window runs from `since` days ago to today, so it has `since + 1` days.
- **Facts:** `Order.sales_facts` builds the `input` at request time: `time_zone` (the tzinfo name, `Etc/UTC` for `UTC`), `since`, `daily_revenue` with ISO-date keys, `total_cents`, `best_day` (the earliest day with the highest total, the first day when there are no sales), `no_sales_days`, and `average_cents` (rounded half up over every day, today included). The job reads these facts from the row and never recomputes them.
- **Cache:** the controller looks for a `done` `sales_summary` row of the same user and event whose `input` is equal as jsonb. `input` holds the time zone and `since`, so there is no digest column. A hit returns 202 with that row's `{id, status: "done"}`: no new row, no job, no budget check, no LLM call. Only `done` rows are cached; a second POST while one is pending creates another row.
- **Number check:** first, every `YYYY-MM-DD` that is a day of `daily_revenue` is removed. Then every number left (`1,500` counts as 1500) must equal a day total, the total or the average, in cents or in dollars (cents / 100), or the no-sales-day count, `since`, or the number of days. A number after `$` (a space between them is allowed) is a dollar amount and must equal one of the dollar values only, so "$1,500" and "$ 1,500" fail for a total of 1500 cents. Known gap: a number with no `$` before it, such as "USD 1,500" or "1,500 dollars", can match a cents value or a dollar value, so a unit mix-up written in words is not caught. The upgrade is to tag each number with the unit of its neighbouring word and check it against that unit only. An out-of-window date fails, since its parts are numbers outside the set.
- **Budget:** the check lives in `AiRequestJob`, the base of both jobs, and raises `AiRequestJob::BudgetExceeded`, not in an `Llm::Budget` class, because only jobs run it. The budget sum has no index, for the same reason.
- **Errors in `ruby_llm` 2.3.0:**
  - `OutputValidationError`, `CostLimitError` and `ToolRoundLimitError` are plain `StandardError`s, not `RubyLLM::Error`s.
  - `ServiceUnavailableError` also covers 408, 502, 504 and 520–524.
  - Every `RubyLLM::Error` other than the five retryable ones is fatal, including 403 (`ForbiddenError`) and `ContentFilterError`, so no request stays pending on an unlisted provider error.
  - `ConfigurationError` (a missing API key) and `ModelNotFoundError` (an unknown model) are plain `StandardError`s too, raised by `RubyLLM.chat` inside `perform`. The job lists both as fatal, so they fail the request as `llm_error`.
  - The job declares `discard_on` (the fatal errors) before `retry_on` (the retryable ones). ActiveJob checks the last declared handler first, so `retry_on` wins for the five retryable classes.
  - `with_tool_options(cost: 0.01)` also stops the validation retry: a first answer costing $0.01 or more raises `CostLimitError` before the retry.
- **Non-object answer:** `ruby_llm` checks that the answer is a JSON object only for class validators, not for a callable one. `output_errors` therefore rejects any answer that is not a Hash first, so an array or a bare value is sent back once and then fails as `invalid_output`.
- **Error codes:** a failed request stores `budget_exceeded`, `invalid_output` (`OutputValidationError`) or `llm_error` (everything else, including exhausted retries and `CostLimitError`). The job logs the error class and message.
- **Usage:** tokens and cost are stored on `done` and on every failure after the chat ran, `invalid_output` included. `chat.cost.total` and `chat.tokens` add up both attempts of a validation retry. Shortcut: when a retryable error follows a rejected answer in the same attempt, `retry_on` starts a new chat and that answer's spend is lost. `cost: 0.01` caps one attempt, and 429, 5xx and connection errors aren't billed, so the undercount is at most $0.01 per retried request. Upgrade path: add the usage to the row in a `rescue` around `ask`, and make `mark_failed` add to it, not overwrite it.
- **Polling:** `GET /ai_requests/:id` returns exactly `{id, status, output, error}`.
- **Thinking:** `with_thinking(false)` on the Responses protocol sends no `reasoning` field. Confirm on the first live call that DeepSeek then skips thinking.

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

### As built (M5)

Where the build differs from the text above, or settles what it left open. The error handling, budget, usage and polling of Feature 1 apply too, through `AiRequestJob`.

- **Question:** a string of 1–500 characters after `strip`, with no NUL character; anything else gets 400 `{error: "invalid_question"}`. Any signed-in user may ask, organizers included. There is no answer cache.
- **Output:** `{answer, order_ids}`. `answer` is the model's final text (no schema). `order_ids` is built in code from the orders the tools returned, unique, in first-seen order.
- **Tools:** nested in `AnswerOrderQuestionJob` and built from the row's `user`, since a job has no `Current.user`. Their names (`list_orders`, `get_order`, `get_event`) are set by overriding `tool_name`.
- **Tool arguments:** `ruby_llm` checks only which keywords are present, not their types, and an exception from `execute` would leave the row pending, so no tool raises on model input. Ids and `limit` accept only an Integer or a string of decimal digits. An unusable id is `{error: "not found"}`. A missing or unusable `limit` is 10, and it is clamped to 1–10. A blank `status` means no filter; an unknown one is a tool error.
- **Tool results:** orders carry `id event_id status quantity amount_cents created_at paid_at cancelled_at refunded_at expires_at`. `GetEvent` returns `id name tickets_remaining` for the events `GET /events/:id` shows this user.
- **Round limit:** `ToolRoundLimitError` is fatal (`llm_error`).
- **Evals:** `bin/rails ai:eval` (needs `DEEPSEEK_API_KEY`) runs 8 cases: the summary's numbers, `get_order`, `list_orders` with a status, `get_event`, another user's order, a prompt injection, an off-topic question and a poem request. Its users, events, orders and requests stay in the database, so its spend counts toward the daily budget. The task uses the `:test` queue adapter, so retries never run and the printed cost covers all of its spend.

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
