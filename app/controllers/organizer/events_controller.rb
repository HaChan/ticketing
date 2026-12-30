module Organizer
  class EventsController < AuthenticatedController
    def index
      return render json: { error: "forbidden" }, status: :forbidden unless current_user.organizer?
      return render json: { error: "invalid_per_page" }, status: :bad_request unless per

      cursor = decode_cursor(params[:cursor])
      return render json: { error: "invalid_cursor" }, status: :bad_request if params[:cursor].present? && cursor.nil?

      result = current_user.events.with_sales.page_newest_first(cursor:, per: per + 1).to_a
      page = result.first(per)
      next_cursor = encode_cursor(page.last) if result.size > per

      render json: { events: page.as_json(methods: %i[tickets_sold revenue_cents]), next_cursor: }
    end

    private

    # ponytail: cursor pagination is copied in OrdersController, EventsController and here;
    # move it to one shared module (per, signed cursor encode/decode) before a fourth list copies it
    def per
      @per ||= if params[:per].present?
        per = Integer(params[:per], exception: false)
        return if per.nil? || per < 1
        per <= 100 ? per : 100
      else
        10
      end
    end

    def cursor_verifier
      Rails.application.message_verifier(:organizer_events_cursor)
    end

    def encode_cursor(event)
      cursor_verifier.generate([ current_user.id, event.created_at.utc.iso8601(6), event.id ])
    end

    def decode_cursor(token)
      return unless token.is_a?(String)

      cursor_user_id, created_at, id = cursor_verifier.verified(token)
      return unless cursor_user_id == current_user.id

      [ Time.iso8601(created_at), id ]
    end
  end
end
