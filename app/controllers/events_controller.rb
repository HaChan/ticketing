class EventsController < ApplicationController
  allow_unauthenticated_access # ponytail: public until M2 (srs §9)

  def sales_report
    unless Event.where(id: params[:event_id]).exists?
      head 404
      return
    end

    unless time_zone
      head 400
      return
    end

    result = Order.daily_revenue(params[:event_id], time_zone:)
    render json: result, status: :ok
  end

  private
  def time_zone
    @time_zone ||= params[:time_zone].present? ? ActiveSupport::TimeZone[params[:time_zone]] : Time.zone
  end
end
