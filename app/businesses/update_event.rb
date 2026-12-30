class UpdateEvent
  class << self
    # Returns true or false like save, with failures in event.errors.
    def call(event:, params:)
      event.assign_attributes(params)
      return false if event.invalid?

      Event.transaction do
        if event.capacity_changed? && !shift_capacity(event)
          event.errors.add(:capacity, "is below tickets sold")
          next false
        end
        event.save!
        event.reload
        true
      end
    end

    private

    # NFR-REL-1: one conditional update, so a concurrent purchase is never overwritten
    def shift_capacity(event)
      Event.where(id: event.id).where("capacity - tickets_remaining <= ?", event.capacity)
        .update_all([ "tickets_remaining = tickets_remaining + :cap - capacity, capacity = :cap", { cap: event.capacity } ]) == 1
    end
  end
end
