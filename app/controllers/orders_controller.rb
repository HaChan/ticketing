class OrdersController < AuthenticatedController
  include CursorPagination

  PURCHASE_ERRORS = {
    PurchaseTicket::SoldOut => [ 409, "sold_out" ],
    PurchaseTicket::EventCancelled => [ 422, "event_cancelled" ],
    PurchaseTicket::EventNotAvailable => [ 422, "event_not_available" ],
    PurchaseTicket::InvalidQuantity => [ 422, "invalid_quantity" ]
  }.freeze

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
    return head :bad_request unless req_key
    return head :not_found unless Event.exists?(create_params[:event_id])

    key = find_key(req_key) || purchase_and_save_response(req_key)
    return head :unprocessable_entity unless key.order_params == create_params.to_h

    render json: key.response_body, status: key.response_status
  end

  private

  def find_key(req_key)
    OrderKey.find_by(key: req_key, user_id: current_user.id)
  end

  def purchase_and_save_response(req_key)
    OrderKey.transaction do
      key = OrderKey.create!(key: req_key, user_id: current_user.id, order_params: create_params.to_h)
      order, status, body = purchase_response
      key.update!(order:, response_status: status, response_body: body)
      key
    end
  rescue ActiveRecord::RecordNotUnique
    find_key(req_key)
  end

  def purchase_response
    order = PurchaseTicket.(event_id: create_params[:event_id], quantity: create_params[:quantity],
      user_id: current_user.id)
    [ order, 201, order.as_json(only: %i[id event_id user_id status quantity amount_cents])
      .merge("expires_at" => order.expires_at.utc.iso8601(6)) ]
  rescue *PURCHASE_ERRORS.keys => e
    status, code = PURCHASE_ERRORS.fetch(e.class)
    [ nil, status, { error: code } ]
  end

  def create_params
    params.permit(:event_id, :quantity)
  end

  def user_id
    params[:user_id]
  end
end
