class Order < ApplicationRecord
  belongs_to :event
  class << self
    def daily_revenue(event_id, since: 30)
      where(event_id:).where(created_at: since.days.ago.beginning_of_day..Time.current)
        .where(status: "paid")
        .group("DATE(created_at)")
        .order("DATE(created_at)")
        .sum(:amount_cents)
    end
  end
end
