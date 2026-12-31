class OrdersController < AuthenticatedController
  include CursorPagination

  skip_before_action :require_authentication, only: :index
  rate_limit to: 10, within: 1.minute, by: -> { Current.user.id }, only: :create

  def index
    cursor = decode_cursor(:orders_cursor, params[:cursor], owner: user_id)
    return render json: { error: "invalid_per_page" }, status: :bad_request unless per
    return render json: { error: "invalid_cursor" },
      status: :bad_request if params[:cursor].present? && cursor.nil?

    result = Order.page_after(user_id, cursor:, per: per + 1).to_a
    page = result.first(per)
    next_cursor = encode_cursor(:orders_cursor, page.last.created_at, page.last.id, owner: user_id) if result.size > per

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
          key = OrderKey.create!(key: req_key, user_id: current_user.id,
            order_params: create_params.to_h)
          status, body = begin
            order = PurchaseTicket.(event_id: create_params[:event_id], quantity: create_params[:quantity],
              user_id: current_user.id)
            [ 201, order.as_json(only: %i[id event_id user_id status quantity amount_cents])
              .merge("expires_at" => order.expires_at.utc.iso8601(6)) ]
          rescue PurchaseTicket::SoldOut
            [ 409, { error: "sold_out" } ]
          rescue PurchaseTicket::EventCancelled
            [ 422, { error: "event_cancelled" } ]
          rescue PurchaseTicket::EventNotAvailable
            [ 422, { error: "event_not_available" } ]
          rescue PurchaseTicket::InvalidQuantity
            [ 422, { error: "invalid_quantity" } ]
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
  def find_key(req_key)
    OrderKey.find_by(key: req_key, user_id: current_user.id)
  end

  def same_key_flow(key)
    if key.order_params == create_params.to_h
      render json: key.response_body, status: key.response_status
    else
      head 422
    end
  end

  def create_params
    params.permit(:event_id, :quantity)
  end

  def user_id
    params[:user_id]
  end
end
