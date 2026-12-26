FactoryBot.define do
  factory :ticket do
    order
    ticket_category { order.ticket_category }
    sequence(:code) { |n| "TKT-FACTORY#{n}" }
  end
end
