class ApplicationController < ActionController::API
  include ActionController::HttpAuthentication::Token::ControllerMethods

  before_action :require_authentication

  class << self
    def allow_unauthenticated_access(**options) = skip_before_action(:require_authentication, **options)
  end

  private
  def require_authentication
    Current.session = authenticate_with_http_token { |token, _| Session.authenticate(token) }
    render json: { error: "unauthorized" }, status: :unauthorized unless Current.session
  end
end
