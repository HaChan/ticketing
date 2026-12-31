module Organizer
  class EventsController < AuthenticatedController
    include CursorPagination

    def index
      return render json: { error: "forbidden" }, status: :forbidden unless current_user.organizer?

      as = ->(event) { event.as_json(methods: %i[tickets_sold revenue_cents]) }
      render_page(:events, :organizer_events_cursor, by: :created_at, as:, owner: current_user.id) do |cursor, limit|
        current_user.events.with_sales.page_newest_first(cursor:, per: limit)
      end
    end
  end
end
