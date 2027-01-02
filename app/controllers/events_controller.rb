class EventsController < AuthenticatedController
  include CursorPagination

  skip_before_action :require_authentication, only: %i[index show]
  before_action :resume_session, only: :show
  rate_limit to: 5, within: 1.minute, by: -> { Current.user.id }, only: :sales_summary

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
    time_zone = report_time_zone(event)
    return head :bad_request unless time_zone

    render json: Order.daily_revenue(event.id, time_zone:)
  end

  def sales_summary
    event = current_user.events.find(params[:id])
    time_zone = report_time_zone(event)
    return head :bad_request unless time_zone

    since = summary_since
    return render json: { error: "invalid_since" }, status: :bad_request unless since

    input = Order.sales_facts(event.id, since:, time_zone:)
    summaries = current_user.ai_requests.sales_summary.where(event:)
    ai_request = summaries.done.find_by("input = ?::jsonb", input.to_json)
    unless ai_request
      ai_request = summaries.create!(input:)
      SummarizeSalesJob.perform_later(ai_request_id: ai_request.id)
    end
    render json: ai_request.slice(:id, :status), status: :accepted
  end

  def index
    cursor = decode_cursor(:events_cursor, params[:cursor])
    return render json: { error: "invalid_per_page" }, status: :bad_request unless per
    return render json: { error: "invalid_cursor" },
      status: :bad_request if params[:cursor].present? && cursor.nil?

    result = Event.upcoming_page(cursor:, per: per + 1).to_a
    render json: {
      events: result.first(per).map(&:as_public_json),
      next_cursor: next_cursor(:events_cursor, result, by: :starts_at),
    }
  end

  private

  def report_time_zone(event)
    time_zone = params[:time_zone].presence || event.time_zone
    ActiveSupport::TimeZone[time_zone] if time_zone.is_a?(String)
  end

  def summary_since
    since = params.fetch(:since, "30").to_s
    since.to_i if since.match?(/\A\d+\z/) && since.to_i.in?(1..90)
  end

  def event_params
    params.permit(:name, :description, :venue, :starts_at, :time_zone, :price_cents, :capacity)
  end
end
