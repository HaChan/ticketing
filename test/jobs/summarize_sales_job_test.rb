require "test_helper"

class SummarizeSalesJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    travel_to Time.utc(2026, 12, 28, 12)
    @ai_request = create(:ai_request, input: input)
  end

  test "success saves the output, the tokens and the cost" do
    stub_replies reply, cost: 0.001

    perform

    assert_equal "done", @ai_request.status
    assert_equal JSON.parse(reply), @ai_request.output
    assert_equal [1, 1, 2000], [@ai_request.input_tokens, @ai_request.output_tokens, @ai_request.cost_microusd]
    assert_llm_requests 1
  end

  test "asks deepseek-flash with thinking off, the schema and the input facts" do
    stub_replies reply, cost: 0.001

    perform

    assert_llm_requested :chat, model: "deepseek-flash", thinking: ->(t) { t&.disabled? },
      schema: ->(s) { s.to_s.include?("total_cents") }, input: ->(m) { m.last.content.include?("2026-12-26") }
  end

  test "a summary may cite in-window dates, the window length, no-sales days, the average and money as cents or dollars" do
    stub_replies reply(summary: "Over 30 days (31 days) sales reached $15.00 (1500 cents); " \
      "best was 2026-12-26 with $12; 29 days had no sales; average 48 cents, or $0.48."), cost: 0.001

    perform

    assert_equal "done", @ai_request.status
    assert_llm_requests 1
  end

  test "an invented number is sent back once, and a corrected answer is saved" do
    stub_replies reply(summary: "You sold 99 tickets."), reply, cost: 0.001

    perform

    assert_equal "done", @ai_request.status
    assert_llm_requests 2
    assert_includes llm_requests.last.input.last.content, "99"
    assert_equal 4000, @ai_request.cost_microusd
  end

  test "an invented number twice fails the request as invalid_output and keeps the spend" do
    stub_replies reply(summary: "You sold 99 tickets."), cost: 0.001

    perform

    assert_equal ["failed", "invalid_output", 4000, nil],
      [@ai_request.status, @ai_request.error, @ai_request.cost_microusd, @ai_request.output]
    assert_llm_requests 2
  end

  test "a wrong best_day, a wrong total or an out-of-window date is rejected" do
    [
      { best_day: "2026-12-28" },
      { total_cents: 1600 },
      { summary: "Sales began on 2026-10-01." },
    ].each do |wrong|
      @ai_request = create(:ai_request, input: input)
      stub_replies reply(**wrong), cost: 0.001

      assert_llm_requests(2) { perform }

      assert_equal ["failed", "invalid_output"], [@ai_request.status, @ai_request.error], wrong.inspect
    end
  end

  test "RateLimitError is retried, and exhausted retries fail the request as llm_error" do
    stub_replies RubyLLM::RateLimitError.new("slow")

    perform

    assert_equal "pending", @ai_request.status
    assert_enqueued_jobs 1, only: SummarizeSalesJob

    clear_enqueued_jobs
    assert_llm_requests(5) do
      perform_enqueued_jobs { SummarizeSalesJob.perform_later(ai_request_id: @ai_request.id) }
    end

    @ai_request.reload
    assert_equal ["failed", "llm_error"], [@ai_request.status, @ai_request.error]
  end

  test "UnauthorizedError fails the request at once as llm_error" do
    stub_replies RubyLLM::UnauthorizedError.new("bad key")

    perform

    assert_equal ["failed", "llm_error"], [@ai_request.status, @ai_request.error]
    assert_no_enqueued_jobs
  end

  test "a missing API key or unknown model fails the request as llm_error" do
    [RubyLLM::ConfigurationError.new("not configured"), RubyLLM::ModelNotFoundError.new("unknown")].each do |error|
      @ai_request = create(:ai_request, input: input)
      stub_replies error

      perform

      assert_equal ["failed", "llm_error"], [@ai_request.status, @ai_request.error]
    end
    assert_no_enqueued_jobs
  end

  test "a cents figure written as dollars is rejected" do
    ["Sales reached $1,500.", "Sales reached $ 1,500.", "Best was $1200 on 2026-12-26."].each do |summary|
      @ai_request = create(:ai_request, input: input)
      stub_replies reply(summary:), cost: 0.001

      perform

      assert_equal ["failed", "invalid_output"], [@ai_request.status, @ai_request.error], summary
    end
  end

  test "an answer that is not a JSON object is sent back once, then fails as invalid_output" do
    stub_replies "[1]", cost: 0.001

    perform

    assert_equal ["failed", "invalid_output"], [@ai_request.status, @ai_request.error]
    assert_llm_requests 2
  end

  test "budget: a request is blocked once today's spend reaches the cap" do
    create(:ai_request, cost_microusd: 1_000_000)

    perform

    assert_equal ["failed", "budget_exceeded"], [@ai_request.status, @ai_request.error]
    assert_no_llm_requests
  end

  test "budget: yesterday's spend doesn't count" do
    create(:ai_request, cost_microusd: 5_000_000, created_at: Time.utc(2026, 12, 27, 23, 59))
    create(:ai_request, cost_microusd: 999_999)
    stub_replies reply, cost: 0.001

    perform

    assert_equal "done", @ai_request.status
  end

  test "a request that is no longer pending is left alone" do
    @ai_request = create(:ai_request, :done, input: input)

    assert_no_changes -> { @ai_request.reload.attributes } do
      SummarizeSalesJob.perform_now(ai_request_id: @ai_request.id)
    end

    assert_no_llm_requests
  end

  private

  def perform
    SummarizeSalesJob.perform_now(ai_request_id: @ai_request.id)
    @ai_request.reload
  end

  def input
    days = (Date.new(2026, 11, 28)..Date.new(2026, 12, 28)).to_h { [_1.iso8601, 0] }
    {
      time_zone: "Etc/UTC", since: 30, daily_revenue: days.merge("2026-12-26" => 1200, "2026-12-28" => 300),
      total_cents: 1500, best_day: "2026-12-26", no_sales_days: 29, average_cents: 48,
    }
  end

  def reply(summary: "Sales reached 1500 cents.", best_day: "2026-12-26", total_cents: 1500)
    { summary:, best_day:, total_cents: }.to_json
  end
end

class RubyLlmConfigTest < ActiveSupport::TestCase
  test "DeepSeek uses the Responses protocol, the only one that takes a schema" do
    assert_equal "responses", RubyLLM.config.deepseek_protocol.to_s
  end
end
