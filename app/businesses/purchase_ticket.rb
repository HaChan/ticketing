class PurchaseTicket
  class SoldOut < StandardError
  end

  class << self
    def call(event_id:, user_id:, after_read: nil)
      Order.transaction do
        nums = Event.where(id: event_id).where("tickets_remaining > 0")
          .update_all("tickets_remaining = tickets_remaining - 1")
        after_read.() if after_read

        raise SoldOut if nums < 1
        Order.create!(event_id:, user_id:, status: "paid")
      end
    end
  end
end
