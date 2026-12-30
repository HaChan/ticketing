class Order < ApplicationRecord
  belongs_to :event
  enum :status, { pending: "pending", paid: "paid", refunded: "refunded", cancelled: "cancelled" }, validate: true
  class << self
    def daily_revenue(event_id, since: 30, time_zone: Time.zone)
      end_date = Time.current.in_time_zone(time_zone)
      start_date = (end_date - since.days).beginning_of_day
      day_spine_sql = ApplicationRecord.sanitize_sql_array([
        "SELECT generate_series(?::date, ?::date, '1 day'::interval)::date AS day",
        start_date.to_date, end_date.to_date
      ])
      local_day = ApplicationRecord.sanitize_sql_array([
        "DATE((orders.created_at AT TIME ZONE 'UTC') AT TIME ZONE ?)", time_zone.tzinfo.name
      ])
      daily_revenue_sql = where(event_id:).where(created_at: start_date..end_date)
        .where(status: "paid").group(Arel.sql(local_day))
        .select("#{local_day} AS day, SUM(orders.amount_cents)::bigint total_cents")
        .to_sql
      with(
        day_spine: Arel.sql(day_spine_sql),
        daily_revenue: Arel.sql(daily_revenue_sql)
      ).from("day_spine d")
        .joins("LEFT JOIN daily_revenue dv ON d.day = dv.day")
        .order("d.day")
        .pluck(Arel.sql "d.day, COALESCE(total_cents, 0)").to_h
    end

    def page_by_offset(user_id, page: 1, per: 10)
      where(user_id:).order(created_at: :desc, id: :desc)
        .limit(per).offset((page-1)*per)
    end

    def page_after(user_id, cursor: nil, per: 10)
      relation = where(user_id:)
        .order(created_at: :desc, id: :desc).limit(per)
      cursor.present? ? relation.where("(created_at, id) < (?, ?)", *cursor) : relation
    end
  end

  # ponytail: one ticket per order until FR-ORD-1 adds quantity
  def refund_or_cancel
    return false unless paid? || pending?

    transaction do
      changed = Order.where(id:, status:)
        .update_all(status: paid? ? :refunded : :cancelled, updated_at: Time.current) == 1
      if changed
        Event.where(id: event_id).where("tickets_remaining < capacity")
          .update_all("tickets_remaining = tickets_remaining + 1")
      end
      changed
    end
  end
end
