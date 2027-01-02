class AiRequestsController < AuthenticatedController
  def show
    ai_request = current_user.ai_requests.find(params[:id])
    render json: ai_request.slice(:id, :status, :output, :error)
  end
end
