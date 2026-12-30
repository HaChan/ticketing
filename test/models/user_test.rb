require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "database rejects an uppercase email and an unknown role" do
    user = User.create!(email: "a@example.com", password: "a" * 12, role: "buyer")

    [ "email = 'A@EXAMPLE.COM'", "role = 'admin'" ].each do |set|
      assert_raises(ActiveRecord::CheckViolation) do
        User.transaction(requires_new: true) do
          User.connection.execute("UPDATE users SET #{set} WHERE id = #{user.id}")
        end
      end
    end
  end
end
