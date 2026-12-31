FactoryBot.define do
  factory :event do
    name { "Concert" }
    tickets_remaining { 10 }
    association :organizer, factory: %i[user organizer]
    description { "Live show" }
    venue { "Main hall" }
    starts_at { 1.month.from_now }
    time_zone { "UTC" }
    price_cents { 1000 }
    capacity { 10 }

    trait :published do
      status { "published" }
    end
  end
end
