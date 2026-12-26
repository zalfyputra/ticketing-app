FactoryBot.define do
  factory :event do
    association :organizer, factory: [ :user, :organizer ]
    title { "Konser Akbar" }
    event_type { "concert" }
    venue { "Gelora Bung Karno" }
    city { "Jakarta" }
    status { "published" }
    sale_starts_at { 1.day.ago }
    sale_ends_at { 7.days.from_now }
    starts_at { 14.days.from_now }

    trait :draft do
      status { "draft" }
    end

    trait :not_started do
      sale_starts_at { 1.day.from_now }
    end

    trait :ended do
      sale_starts_at { 7.days.ago }
      sale_ends_at { 1.day.ago }
    end
  end
end
