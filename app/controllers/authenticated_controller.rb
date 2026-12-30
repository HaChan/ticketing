class AuthenticatedController < ApplicationController
  include ActionController::HttpAuthentication::Token::ControllerMethods

  before_action :require_authentication

  private
  def current_user = Current.user

  def require_authentication
    Current.session = authenticate_with_http_token { |token, _| Session.authenticate(token) }
    render json: { error: "unauthorized" }, status: :unauthorized unless Current.session
  end
end
