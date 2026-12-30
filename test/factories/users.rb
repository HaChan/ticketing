FactoryBot.define do
  factory :user do
    sequence(:email) { "user#{_1}@example.com" }
    password { "a" * 12 }
    role { "buyer" }

    trait :organizer do
      role { "organizer" }
    end
  end
end
