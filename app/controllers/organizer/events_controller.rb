module Organizer
  class EventsController < AuthenticatedController
    include CursorPagination

    before_action :require_organizer

    def index
      return render json: { error: "invalid_per_page" }, status: :bad_request unless per

      cursor = decode_cursor(:organizer_events_cursor, params[:cursor], owner: current_user.id)
      return render json: { error: "invalid_cursor" }, status: :bad_request if params[:cursor].present? && cursor.nil?

      result = current_user.events.with_sales.page_newest_first(cursor:, per: per + 1).to_a
      render json: {
        events: result.first(per).as_json(methods: %i[tickets_sold revenue_cents]),
        next_cursor: next_cursor(:organizer_events_cursor, result, by: :created_at, owner: current_user.id),
      }
    end

    private

    def require_organizer
      render json: { error: "forbidden" }, status: :forbidden unless current_user.organizer?
    end
  end
end
