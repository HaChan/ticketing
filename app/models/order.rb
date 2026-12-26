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
end
