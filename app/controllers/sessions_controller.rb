class SessionsController < AuthenticatedController
  skip_before_action :require_authentication, only: :create
  rate_limit to: 10, within: 3.minutes, only: :create

  def create
    creds = session_params
    # to_s: authenticate_by raises on a missing key and calls #empty? on the password
    user = User.authenticate_by(email: creds[:email].to_s, password: creds[:password].to_s)
    return render json: { error: "invalid_credentials" }, status: :unauthorized unless user

    record = user.sessions.create!(ip_address: request.remote_ip, user_agent: request.user_agent)
    render json: { token: record.token }, status: :created
  end

  def destroy
    Current.session.destroy!
    head :no_content
  end

  private

  def session_params
    params.permit(:email, :password)
  end
end
