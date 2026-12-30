class MeController < AuthenticatedController
  def show
    render json: Current.user
  end
end
