class SummarizeSalesJob < AiRequestJob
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

  private

  def answer(chat)
    chat.with_instructions(INSTRUCTIONS).with_schema(SCHEMA, validate: method(:output_errors), retries: 1)
      .ask(@ai_request.input.to_json).parsed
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
