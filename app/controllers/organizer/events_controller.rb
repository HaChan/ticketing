module Organizer
  class EventsController < AuthenticatedController
    include CursorPagination

    def index
      return render json: { error: "forbidden" }, status: :forbidden unless current_user.organizer?
      return render json: { error: "invalid_per_page" }, status: :bad_request unless per

      cursor = decode_cursor(:organizer_events_cursor, params[:cursor], owner: current_user.id)
      return render json: { error: "invalid_cursor" }, status: :bad_request if params[:cursor].present? && cursor.nil?

      result = current_user.events.with_sales.page_newest_first(cursor:, per: per + 1).to_a
      page = result.first(per)
      next_cursor = encode_cursor(:organizer_events_cursor, page.last.created_at, page.last.id, owner: current_user.id) if result.size > per

      render json: { events: page.as_json(methods: %i[tickets_sold revenue_cents]), next_cursor: }
    end
  end
end
