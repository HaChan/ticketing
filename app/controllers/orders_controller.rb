class OrdersController < AuthenticatedController
  include CursorPagination

  PURCHASE_ERRORS = {
    PurchaseTicket::SoldOut => [409, "sold_out"],
    PurchaseTicket::EventCancelled => [422, "event_cancelled"],
    PurchaseTicket::EventNotAvailable => [422, "event_not_available"],
    PurchaseTicket::InvalidQuantity => [422, "invalid_quantity"],
  }.freeze

  PAY_ERRORS = {
    PayOrder::NotPayable => [409, "order_not_payable"],
    PayOrder::InvalidPaymentToken => [422, "invalid_payment_token"],
    PaymentGateway::Declined => [402, "payment_declined"],
    PaymentGateway::Unavailable => [503, "payment_unavailable"],
  }.freeze

  REFUND_ERRORS = {
    RefundOrder::NotRefundable => [409, "order_not_refundable"],
    RefundOrder::Failed => [409, "refund_failed"],
    PaymentGateway::Unavailable => [503, "payment_unavailable"],
  }.freeze

  rate_limit to: 10, within: 1.minute, by: -> { Current.user.id }, only: :create

  def index
    cursor = decode_cursor(:orders_cursor, params[:cursor], owner: user_id)
    return render json: { error: "invalid_per_page" }, status: :bad_request unless per
    return render json: { error: "invalid_cursor" },
      status: :bad_request if params[:cursor].present? && cursor.nil?

    result = Order.page_after(user_id, cursor:, per: per + 1).to_a
    render json: {
      orders: result.first(per).map { |order| order_json(order) },
      next_cursor: next_cursor(:orders_cursor, result, by: :created_at, owner: user_id),
    }
  end

  def show
    order = current_user.orders.find(params[:id])
    render json: order_detail_json(order)
  end

  def create
    req_key = request.headers["Idempotency-Key"]
    return head :bad_request unless req_key
    return head :not_found unless Event.exists?(create_params[:event_id])

    key = find_key(req_key) || purchase_and_save_response(req_key)
    return head :unprocessable_entity unless key.order_params == create_params.to_h

    render json: key.response_body, status: key.response_status
  end

  def pay
    order = PayOrder.(
      order: current_user.orders.find(params[:id]),
      payment_token: params[:payment_token],
    )
    render json: {
      id: order.id, status: order.status, paid_at: order.paid_at&.utc&.iso8601(6), payment_ref: order.payment_ref,
    }
  rescue *PAY_ERRORS.keys => e
    status, code = PAY_ERRORS.fetch(e.class)
    render json: { error: code }, status:
  end

  def cancel
    order = current_user.orders.find(params[:id])
    return render json: { error: "order_not_cancellable" }, status: :conflict unless order.cancel!

    order.reload # cancel! writes with update_all, which leaves this copy stale
    render json: { id: order.id, status: order.status, cancelled_at: order.cancelled_at.utc.iso8601(6) }
  end

  def refund
    order = RefundOrder.(order: current_user.orders.find(params[:id]))
    render json: { id: order.id, status: order.status, refunded_at: order.refunded_at&.utc&.iso8601(6) }
  rescue *REFUND_ERRORS.keys => e
    status, code = REFUND_ERRORS.fetch(e.class)
    render json: { error: code }, status:
  end

  private

  def find_key(req_key)
    OrderKey.find_by(key: req_key, user_id:)
  end

  def purchase_and_save_response(req_key)
    OrderKey.transaction do
      key = OrderKey.create!(key: req_key, user_id:, order_params: create_params.to_h)
      order, status, body = purchase_response
      key.update!(order:, response_status: status, response_body: body)
      key
    end
  rescue ActiveRecord::RecordNotUnique
    find_key(req_key)
  end

  def purchase_response
    order = PurchaseTicket.(event_id: create_params[:event_id], quantity: create_params[:quantity],
      user_id:,)
    [order, 201, order.as_json(only: %i[id event_id user_id status quantity amount_cents])
      .merge("expires_at" => order.expires_at.utc.iso8601(6)),]
  rescue *PURCHASE_ERRORS.keys => e
    status, code = PURCHASE_ERRORS.fetch(e.class)
    [nil, status, { error: code }]
  end

  def order_json(order)
    { id: order.id, user_id: order.user_id, event_id: order.event_id, status: order.status,
      amount_cents: order.amount_cents, created_at: order.created_at.utc.iso8601(6), }
  end

  def order_detail_json(order)
    order_json(order).merge(
      quantity: order.quantity,
      expires_at: order.expires_at&.utc&.iso8601(6),
      paid_at: order.paid_at&.utc&.iso8601(6),
      cancelled_at: order.cancelled_at&.utc&.iso8601(6),
      refunded_at: order.refunded_at&.utc&.iso8601(6),
    )
  end

  def create_params
    params.permit(:event_id, :quantity)
  end

  def user_id
    current_user.id
  end
end
