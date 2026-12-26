FactoryBot.define do
  factory :user do
    name { "Budi Santoso" }
    sequence(:email) { |n| "user#{n}@example.com" }
    password { "password123" }

    trait :organizer do
      role { "organizer" }
    end
  end
end
