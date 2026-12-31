class EventsController < AuthenticatedController
  include CursorPagination

  skip_before_action :require_authentication, only: %i[index show]
  before_action :resume_session, only: :show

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

  def show
    render json: Event.visible_to(current_user).find(params[:id]).as_public_json
  end

  def publish
    event = current_user.events.find(params[:id])
    return render json: { error: "invalid_status" }, status: :conflict unless event.publish!

    render json: event
  end

  def cancel
    event = current_user.events.find(params[:id])
    return render json: { error: "invalid_status" }, status: :conflict unless event.cancel!

    CancelEventOrdersJob.perform_later(event_id: event.id)
    render json: event
  end

  def sales_report
    event = current_user.events.find(params[:id])
    time_zone = ActiveSupport::TimeZone[params[:time_zone].presence || event.time_zone]
    return head :bad_request unless time_zone

    render json: Order.daily_revenue(event.id, time_zone:)
  end

  def index
    cursor = decode_cursor(:events_cursor, params[:cursor])
    return render json: { error: "invalid_per_page" }, status: :bad_request unless per
    return render json: { error: "invalid_cursor" },
      status: :bad_request if params[:cursor].present? && cursor.nil?

    result = Event.upcoming_page(cursor:, per: per + 1).to_a
    page = result.first(per)
    next_cursor = encode_cursor(:events_cursor, page.last.starts_at, page.last.id) if result.size > per
    render json: { events: page.map(&:as_public_json), next_cursor: }
  end

  private
  def event_params
    params.permit(:name, :description, :venue, :starts_at, :time_zone, :price_cents, :capacity)
  end
end
