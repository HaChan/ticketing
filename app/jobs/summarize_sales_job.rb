class SummarizeSalesJob < ApplicationJob
  class BudgetExceeded < StandardError; end

  SCHEMA = {
    type: "object",
    properties: { summary: { type: "string" }, best_day: { type: "string" }, total_cents: { type: "integer" } },
    required: %w[summary best_day total_cents],
    additionalProperties: false,
  }.freeze

  INSTRUCTIONS = <<~TEXT.freeze
    You summarize an event's daily sales report for its organizer in 2 or 3 sentences.
    The input is JSON: daily_revenue maps each day (YYYY-MM-DD) to revenue in cents, and the other keys are facts about it.
    Use only numbers that appear in the input. Money may be written in cents or in dollars (cents / 100).
    Write dates as YYYY-MM-DD. Set best_day and total_cents to the input's values.
  TEXT

  discard_on RubyLLM::Error, RubyLLM::ConfigurationError, RubyLLM::ModelNotFoundError, RubyLLM::OutputValidationError,
    RubyLLM::CostLimitError, BudgetExceeded do |job, error|
    job.mark_failed(error)
  end
  retry_on RubyLLM::RateLimitError, RubyLLM::ServerError, RubyLLM::ServiceUnavailableError, RubyLLM::OverloadedError,
    RubyLLM::ConnectionError, wait: :polynomially_longer, attempts: 5 do |job, error|
    job.mark_failed(error)
  end

  def perform(ai_request_id:)
    @ai_request = AiRequest.find_by(id: ai_request_id)
    return unless @ai_request&.pending?

    raise BudgetExceeded if over_budget?

    @chat = RubyLLM.chat.with_thinking(false).with_instructions(INSTRUCTIONS)
      .with_schema(SCHEMA, validate: method(:output_errors), retries: 1).with_tool_options(cost: 0.01)
    reply = @chat.ask(@ai_request.input.to_json)
    @ai_request.update!(status: :done, output: reply.parsed, **usage)
    logger.info "SummarizeSalesJob ai_request_id=#{ai_request_id} status=done " \
      "cost_microusd=#{@ai_request.cost_microusd}"
  end

  def mark_failed(error)
    code = case error
    when BudgetExceeded then "budget_exceeded"
    when RubyLLM::OutputValidationError then "invalid_output"
    else "llm_error"
    end
    @ai_request.update!(status: :failed, error: code, **usage)
    logger.warn "SummarizeSalesJob ai_request_id=#{@ai_request.id} status=failed error=#{code} " \
      "cost_microusd=#{@ai_request.cost_microusd} reason=#{error.class}: #{error.message}"
  end

  private

  def over_budget?
    spent = AiRequest.where(created_at: Time.current.utc.all_day).sum(:cost_microusd)
    spent >= BigDecimal(ENV.fetch("LLM_DAILY_BUDGET_USD", "1")) * 1_000_000
  end

  def usage
    return {} unless @chat

    {
      input_tokens: @chat.tokens.input.to_i, output_tokens: @chat.tokens.output.to_i,
      cost_microusd: (@chat.cost.total.to_f * 2 * 1_000_000).ceil,
    }
  end

  def output_errors(output)
    return ["The answer is not a JSON object."] unless output.is_a?(Hash)

    input = @ai_request.input
    errors = []
    errors << "best_day must be #{input["best_day"]}" unless output["best_day"] == input["best_day"]
    errors << "total_cents must be #{input["total_cents"]}" unless output["total_cents"] == input["total_cents"]
    invented = invented_numbers(output["summary"].to_s, input)
    errors << "summary has numbers not in the input: #{invented.join(", ")}" if invented.any?
    errors
  end

  def invented_numbers(summary, input)
    days = input["daily_revenue"]
    cents = [*days.values, input["total_cents"], input["average_cents"]]
    dollars = cents.to_set { Rational(_1, 100) }
    allowed = [*cents, input["no_sales_days"], input["since"], days.size].to_set { Rational(_1) } | dollars
    summary.gsub(/\d{4}-\d{2}-\d{2}/) { days.key?(_1) ? " " : _1 }.scan(/(\$?)\s*(\d[\d,]*(?:\.\d+)?)/)
      .filter_map { |sign, number| number unless (sign.empty? ? allowed : dollars).include?(Rational(number.delete(","))) }
  end
end
