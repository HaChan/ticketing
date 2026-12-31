FactoryBot.define do
  factory :order do
    event
    # ponytail: orders.user_id has no FK until M3; switch to `user` then.
    user_id { 1 }
    expires_at { 15.minutes.from_now }
  end
end
