class OrdersController < ApplicationController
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
end
