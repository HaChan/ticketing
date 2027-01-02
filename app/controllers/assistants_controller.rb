class AssistantsController < AuthenticatedController
  rate_limit to: 5, within: 1.minute, by: -> { Current.user.id }, only: :create

  def create
    question = params[:question].try(:strip)
    unless question.to_s.length.between?(1, 500) && !question.include?("\0")
      return render json: { error: "invalid_question" }, status: :bad_request
    end

    ai_request = current_user.ai_requests.order_question.create!(input: { question: })
    AnswerOrderQuestionJob.perform_later(ai_request_id: ai_request.id)
    render json: ai_request.slice(:id, :status), status: :accepted
  end
end
