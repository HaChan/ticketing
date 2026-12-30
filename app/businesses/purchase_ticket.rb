class PurchaseTicket
  class SoldOut < StandardError
  end

  class EventCancelled < StandardError
  end

  class << self
    def call(event_id:, user_id:, after_read: nil)
      Order.transaction do
        nums = Event.where(id: event_id).where("tickets_remaining > 0").where.not(status: :cancelled)
          .update_all("tickets_remaining = tickets_remaining - 1")
        after_read.() if after_read

        if nums < 1
          raise EventCancelled if Event.cancelled.exists?(event_id)
          raise SoldOut
        end

        Order.create!(event_id:, user_id:, status: "paid")
      end
    end
  end
end
