FactoryBot.define do
  factory :ticket_category do
    event
    sequence(:name) { |n| "Category #{n}" }
    price_idr { 250_000 }
    quota { 10 }
    available_count { quota }
  end
end
