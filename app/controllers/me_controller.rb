class MeController < AuthenticatedController
  def show
    render json: current_user
  end
end
