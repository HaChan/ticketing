module CursorPagination
  private

  def render_page(name, purpose, by:, as:, owner: nil)
    return render json: { error: "invalid_per_page" }, status: :bad_request unless per

    cursor = decode_cursor(purpose, params[:cursor], owner:)
    return render json: { error: "invalid_cursor" }, status: :bad_request if params[:cursor].present? && cursor.nil?

    rows = yield(cursor, per + 1).to_a
    render json: { name => rows.first(per).map(&as), next_cursor: next_cursor(purpose, rows, by:, owner:) }
  end

  def next_cursor(purpose, rows, by:, owner:)
    return if rows.size <= per

    last = rows[per - 1]
    encode_cursor(purpose, last.public_send(by), last.id, owner:)
  end

  def per
    @per ||= if params[:per].present?
      per = Integer(params[:per], exception: false)
      return if per.nil? || per < 1

      [per, 100].min
    else
      10
    end
  end

  def encode_cursor(purpose, time, id, owner: nil)
    Rails.application.message_verifier(purpose).generate([*Array(owner), time.utc.iso8601(6), id])
  end

  def decode_cursor(purpose, token, owner: nil)
    return unless token.is_a?(String)

    *cursor_owner, time, id = Rails.application.message_verifier(purpose).verified(token)
    [Time.iso8601(time), id] if time && cursor_owner == Array(owner)
  end
end
