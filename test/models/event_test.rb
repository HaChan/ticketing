require "test_helper"

class EventTest < ActiveSupport::TestCase
  test "database rejects bad price, capacity, status, stock above capacity and a missing organizer" do
    event = create(:event)

    {
      "price_cents = -1" => ActiveRecord::CheckViolation,
      "capacity = 0" => ActiveRecord::CheckViolation,
      "status = 'archived'" => ActiveRecord::CheckViolation,
      "tickets_remaining = capacity + 1" => ActiveRecord::CheckViolation,
      "organizer_id = NULL" => ActiveRecord::NotNullViolation,
    }.each do |set, error|
      assert_raises(error, set) do
        Event.transaction(requires_new: true) do
          Event.connection.execute("UPDATE events SET #{set} WHERE id = #{event.id}")
        end
      end
    end
  end
end
