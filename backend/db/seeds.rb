# Demo data. Running it again adds only what is missing: it never changes stock, orders, dates or passwords.

# The database can be production even when the seeds run on a developer's machine.
database_environment = ActiveRecord::Base.connection_pool.internal_metadata[:environment]
production = Rails.env.production? || database_environment == "production"

organizer_password = ENV["ORGANIZER_PASSWORD"].presence || ("password123" unless production)
raise "Set ORGANIZER_PASSWORD before seeding a production database." unless organizer_password

demo_password = ENV["DEMO_PASSWORD"].presence || "password123"

# One transaction, so a failed run leaves no event without its ticket categories.
ActiveRecord::Base.transaction do
  organizer = User.find_or_create_by!(email: "organizer@example.com") do |user|
    user.assign_attributes(name: "Nusantara Live", role: "organizer", password: organizer_password)
  end
  # Sign-up is open, so a stranger could have taken this address first.
  raise "#{organizer.email} exists but is not an organizer. Remove that account, then seed again." unless organizer.organizer?

  { "budi@example.com" => "Budi Santoso", "siti@example.com" => "Siti Rahma", "andi@example.com" => "Andi Wijaya" }
    .each do |email, name|
      User.find_or_create_by!(email:) { |user| user.assign_attributes(name:, password: demo_password) }
    end

  starts_at = 30.days.from_now.change(hour: 19)

  [
    {
      title: "Midnight Tour Jakarta", event_type: "concert", performer: "Nova Lune", venue: "Istora Senayan",
      categories: { "Festival" => [ 2_500_000, 500 ], "CAT 1" => [ 3_500_000, 200 ], "CAT 3" => [ 1_200_000, 1_000 ] }
    },
    {
      title: "Jakarta Harimau vs Bandung Elang", event_type: "sports", venue: "Stadion Utama Gelora Bung Karno",
      categories: { "Tribune" => [ 150_000, 5_000 ], "VIP" => [ 750_000, 300 ] }
    }
  ].each do |attributes|
    organizer.events.find_or_create_by!(title: attributes[:title]) do |event|
      event.assign_attributes(
        **attributes.except(:categories), city: "Jakarta", status: "published",
        starts_at:, sale_starts_at: Time.current, sale_ends_at: starts_at - 1.day
      )
      attributes[:categories].each do |name, (price_idr, quota)|
        event.ticket_categories.build(name:, price_idr:, quota:)
      end
    end
  end
end
