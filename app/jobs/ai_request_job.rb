class AiRequestJob < ApplicationJob
  class BudgetExceeded < StandardError; end

  discard_on RubyLLM::Error, RubyLLM::ConfigurationError, RubyLLM::ModelNotFoundError, RubyLLM::OutputValidationError,
    RubyLLM::CostLimitError, RubyLLM::ToolRoundLimitError, BudgetExceeded do |job, error|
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

    @chat = RubyLLM.chat.with_thinking(false).with_tool_options(cost: 0.01)
    output = answer(@chat)
    @ai_request.update!(status: :done, output:, **usage)
    logger.info "#{self.class.name} ai_request_id=#{ai_request_id} status=done " \
      "cost_microusd=#{@ai_request.cost_microusd}"
  end

  def mark_failed(error)
    code = case error
    when BudgetExceeded then "budget_exceeded"
    when RubyLLM::OutputValidationError then "invalid_output"
    else "llm_error"
    end
    @ai_request.update!(status: :failed, error: code, **usage)
    logger.warn "#{self.class.name} ai_request_id=#{@ai_request.id} status=failed error=#{code} " \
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
end
