class AuthenticatedController < ApplicationController
  include ActionController::HttpAuthentication::Token::ControllerMethods

  before_action :require_authentication

  private

  def current_user = Current.user

  def require_authentication
    render json: { error: "unauthorized" }, status: :unauthorized unless resume_session
  end

  def resume_session
    Current.session = authenticate_with_http_token { |token, _| Session.authenticate(token) }
  end
end
