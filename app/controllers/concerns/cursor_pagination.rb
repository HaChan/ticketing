module CursorPagination
  private

  def per
    @per ||= if params[:per].present?
      per = Integer(params[:per], exception: false)
      return if per.nil? || per < 1

      [ per, 100 ].min
    else
      10
    end
  end

  def encode_cursor(purpose, time, id, owner: nil)
    Rails.application.message_verifier(purpose).generate([ *Array(owner), time.utc.iso8601(6), id ])
  end

  def decode_cursor(purpose, token, owner: nil)
    return unless token.is_a?(String)

    *cursor_owner, time, id = Rails.application.message_verifier(purpose).verified(token)
    [ Time.iso8601(time), id ] if time && cursor_owner == Array(owner)
  end
end
