class PurchaseTicket
  class SoldOut < StandardError
  end

  class EventCancelled < StandardError
  end

  class EventNotAvailable < StandardError
  end

  class InvalidQuantity < StandardError
  end

  class << self
    def call(event_id:, user_id:, quantity:, after_read: nil)
      raise InvalidQuantity unless quantity.is_a?(Integer) && quantity.between?(1, 10)

      Order.transaction do
        now = Time.current
        nums = Event.published.where(id: event_id)
          .where("starts_at > ? AND tickets_remaining >= ?", now, quantity)
          .update_all([ "tickets_remaining = tickets_remaining - ?", quantity ])
        after_read.() if after_read
        event = Event.find(event_id)

        if nums < 1
          raise EventCancelled if event.cancelled?
          raise EventNotAvailable unless event.published? && event.starts_at > now
          raise SoldOut
        end

        Order.create!(event_id:, user_id:, quantity:, status: "pending",
          amount_cents: event.price_cents * quantity, expires_at: now + 15.minutes)
      end
    end
  end
end
