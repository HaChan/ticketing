class EventsController < AuthenticatedController
  skip_before_action :require_authentication, only: :sales_report

  def create
    return render json: { error: "forbidden" }, status: :forbidden unless current_user.organizer?

    event = current_user.events.new(event_params)
    event.tickets_remaining = event.capacity
    if event.save
      render json: event, status: :created
    else
      render json: { error: "invalid_#{event.errors.first.attribute}" }, status: :unprocessable_entity
    end
  end

  def update
    event = current_user.events.find(params[:id])
    if UpdateEvent.(event:, params: event_params)
      render json: event
    else
      render json: { error: "invalid_#{event.errors.first.attribute}" }, status: :unprocessable_entity
    end
  end

  def sales_report
    unless Event.where(id: params[:event_id]).exists?
      head 404
      return
    end

    unless time_zone
      head 400
      return
    end

    result = Order.daily_revenue(params[:event_id], time_zone:)
    render json: result, status: :ok
  end

  private
  def event_params
    params.permit(:name, :description, :venue, :starts_at, :time_zone, :price_cents, :capacity)
  end

  def time_zone
    @time_zone ||= params[:time_zone].present? ? ActiveSupport::TimeZone[params[:time_zone]] : Time.zone
  end
end
