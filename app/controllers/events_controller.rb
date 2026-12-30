class EventsController < AuthenticatedController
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
    if event.update_details(event_params)
      render json: event
    else
      render json: { error: "invalid_#{event.errors.first.attribute}" }, status: :unprocessable_entity
    end
  end

  def sales_report
    event = current_user.events.find(params[:event_id])
    time_zone = ActiveSupport::TimeZone[params[:time_zone].presence || event.time_zone]
    return head :bad_request unless time_zone

    render json: Order.daily_revenue(event.id, time_zone:)
  end

  private
  def event_params
    params.permit(:name, :description, :venue, :starts_at, :time_zone, :price_cents, :capacity)
  end
end
