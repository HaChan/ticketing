class Order < ApplicationRecord
  belongs_to :event
  enum :status, {
    pending: "pending", paid: "paid", refunded: "refunded", cancelled: "cancelled", expired: "expired",
  }, validate: true
  class << self
    def expire_due(batch_size: 100)
      now = Time.current
      expired = 0
      loop do
        count = transaction do
          # Literal 'pending' so the partial index orders_pending_expires_at applies.
          due = where("orders.status = 'pending'").where("orders.expires_at <= ?", now)
          # Events before orders, the lock order of release and mark_paid. SKIP LOCKED never waits, so
          # concurrent runs split the work.
          # ponytail: a constantly busy event can be skipped for a few runs; its holds are never lost.
          event_ids = Event.where(id: due.select(:event_id)).limit(batch_size)
            .lock("FOR NO KEY UPDATE SKIP LOCKED").pluck(:id)
          due.where(event_id: event_ids).limit(batch_size).lock("FOR UPDATE SKIP LOCKED").to_a.count(&:expire!)
        end
        break expired if count.zero?

        expired += count
      end
    end

    def daily_revenue(event_id, since: 30, time_zone: Time.zone)
      end_date = Time.current.in_time_zone(time_zone)
      start_date = (end_date - since.days).beginning_of_day
      local_day = local_day_sql(time_zone)
      daily_revenue_sql = where(event_id:).where(created_at: start_date..end_date)
        .where(status: "paid").group(Arel.sql(local_day))
        .select("#{local_day} AS day, SUM(orders.amount_cents)::bigint total_cents")
        .to_sql
      with(
        day_spine: Arel.sql(day_spine_sql(start_date, end_date)),
        daily_revenue: Arel.sql(daily_revenue_sql),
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

    private

    def day_spine_sql(start_date, end_date)
      sanitize_sql_array([
        "SELECT generate_series(?::date, ?::date, '1 day'::interval)::date AS day",
        start_date.to_date, end_date.to_date,
      ])
    end

    def local_day_sql(time_zone)
      sanitize_sql_array(["DATE((orders.created_at AT TIME ZONE 'UTC') AT TIME ZONE ?)", time_zone.tzinfo.name])
    end
  end

  def payable?
    pending? && expires_at&.future? && !event.cancelled?
  end

  def mark_paid(payment_ref)
    now = Time.current
    live_event = Event.where(id: event_id).where.not(status: :cancelled).lock("FOR SHARE").select(:id)
    Order.where(id:, status: :pending, event_id: live_event).where("expires_at > ?", now)
      .update_all(status: :paid, paid_at: now, payment_ref:, updated_at: now) == 1
  end

  def cancel!
    release(:pending, status: :cancelled, cancelled_at: Time.current)
  end

  def expire! = release(:pending, status: :expired)

  def refund_or_cancel
    return release(:paid, status: :refunded) if paid?
    return cancel! if pending?

    false
  end

  private

  def release(from, **changes)
    transaction do
      # Event before order, the lock order mark_paid uses; the reverse deadlocks.
      Event.where(id: event_id).lock("FOR NO KEY UPDATE").pluck(:id)
      changed = Order.where(id:, status: from).update_all(**changes, updated_at: Time.current) == 1
      if changed
        Event.where(id: event_id)
          .update_all(["tickets_remaining = LEAST(capacity, tickets_remaining + ?)", quantity])
      end
      changed
    end
  end
end
