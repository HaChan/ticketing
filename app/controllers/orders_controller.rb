class OrdersController < ApplicationController
  def index
    cursor = decode_cursor(params[:cursor])
    return render json: { error: "invalid_per_page" }, status: :bad_request unless per
    return render json: { error: "invalid_cursor" },
      status: :bad_request if params[:cursor].present? && cursor.nil?

    result = Order.page_after(user_id, cursor:, per: per + 1).to_a
    page = result.first(per)
    next_cursor = encode_cursor(page.last) if result.size > per

    render json: {
      orders: page.map do |order|
        { id: order.id, user_id: order.user_id, event_id: order.event_id, status: order.status,
          amount_cents: order.amount_cents, created_at: order.created_at.utc.iso8601(6) }
      end,
      next_cursor: next_cursor
    }
  end

  def create
    req_key = request.headers["Idempotency-Key"]
    unless req_key
      head 400
      return
    end
    unless Event.where(id: create_params[:event_id]).exists?
      head 404
      return
    end
    key = find_key(req_key)
    if key
      same_key_flow key
    else
      begin
        OrderKey.transaction do
          key = OrderKey.create!(key: req_key, user_id: create_params[:user_id],
            order_params: create_params.to_h)
          status, body = begin
            order = PurchaseTicket.(**create_params.to_h.symbolize_keys)
            [201, order.as_json(only: %i[id event_id user_id])]
          rescue PurchaseTicket::SoldOut
            [409, { error: "sold_out" }]
          rescue PurchaseTicket::EventCancelled
            [ 422, { error: "event_cancelled" } ]
          end
          key.update!(order:, response_status: status, response_body: body)
        end
        render json: key.response_body, status: key.response_status
      rescue ActiveRecord::RecordNotUnique
        same_key_flow find_key(req_key)
      end
    end
  end

  private
  def find_key req_key
    OrderKey.find_by(key: req_key, user_id: create_params[:user_id])
  end

  def same_key_flow key
    if key.order_params == create_params.to_h
      render json: key.response_body, status: key.response_status
    else
      head 422
    end
  end

  def create_params
    params.permit(%i[event_id user_id])
  end

  def user_id
    params[:user_id]
  end

  # ponytail: cursor pagination is copied in EventsController, Organizer::EventsController and here;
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
    Rails.application.message_verifier(:orders_cursor)
  end

  def encode_cursor(order)
    cursor_verifier.generate([user_id, order.created_at.utc.iso8601(6), order.id])
  end

  def decode_cursor(token)
    return unless token.is_a?(String)

    cursor_user_id, created_at, id = cursor_verifier.verified(token)
    return unless cursor_user_id == user_id

    [Time.iso8601(created_at), id]
  end
end
