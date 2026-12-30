class ApplicationController < ActionController::API
  rescue_from ActionController::TooManyRequests,
    with: -> { render json: { error: "rate_limited" }, status: :too_many_requests }
end
