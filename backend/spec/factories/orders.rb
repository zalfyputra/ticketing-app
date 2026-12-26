FactoryBot.define do
  # Does not take stock: use Orders::Reserve when a spec needs the count to match.
  factory :order do
    association :customer, factory: :user
    ticket_category
    event { ticket_category.event }
    quantity { 1 }
    unit_price_idr { ticket_category.price_idr }
    total_idr { unit_price_idr * quantity }
    status { "pending" }
    expires_at { 10.minutes.from_now }
    sequence(:idempotency_key) { |n| "key-#{n}" }
    sequence(:payment_reference) { |n| "TIX-factory-#{n}" }
  end
end
