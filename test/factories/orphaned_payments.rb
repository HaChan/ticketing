FactoryBot.define do
  factory :orphaned_payment do
    order
    sequence(:payment_ref) { "fake_ref_#{_1}" }
  end
end
