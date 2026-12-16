class PurchaseTicket
  class SoldOut < StandardError
  end

  class << self
    def call(event_id:, user_id:, after_read: nil)
      event = Event.find(event_id)
      after_read.() if after_read

      raise SoldOut if event.tickets_remaining < 1
      Order.transaction do
        Order.create!(event:, user_id:)
        event.tickets_remaining -= 1
        event.save!
      end
    end
  end
end
