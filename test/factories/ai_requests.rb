FactoryBot.define do
  factory :ai_request do
    event
    user { event.organizer }
    kind { "sales_summary" }
    input { {} }

    trait :done do
      status { "done" }
      output { { summary: "s", best_day: "2026-12-26", total_cents: 1500 } }
    end

    trait :failed do
      status { "failed" }
      error { "invalid_output" }
    end
  end
end
