class SignupsController < ApplicationController
  allow_unauthenticated_access

  def create
    user, token = SignUp.(**signup_params.to_h.symbolize_keys,
      ip_address: request.remote_ip, user_agent: request.user_agent)
    render json: { token:, user: user.as_json(only: %i[id email role time_zone]) }, status: :created
  rescue SignUp::EmailTaken
    render json: { error: "email_taken" }, status: :unprocessable_entity
  rescue ActiveRecord::RecordInvalid => e
    render json: { error: "invalid_#{e.record.errors.first.attribute}" }, status: :unprocessable_entity
  end

  private
  def signup_params
    params.permit(:email, :password, :role)
  end
end
