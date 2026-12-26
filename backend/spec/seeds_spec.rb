require "rails_helper"

RSpec.describe "db/seeds.rb" do
  def seed(env = {})
    # Nil removes a variable, so a developer's own .env cannot change the result.
    passwords = { "DEMO_PASSWORD" => nil, "ORGANIZER_PASSWORD" => nil }.merge(env)
    original = ENV.to_h.slice(*passwords.keys)
    ENV.update(passwords)
    Rails.application.load_seed
  ensure
    ENV.update(passwords.transform_values { nil }.merge(original))
  end

  it "creates the accounts, events and ticket categories once, however often it runs" do
    2.times { seed }

    expect(User.organizer.sole.name).to eq("Nusantara Live")
    expect(User.customer.count).to eq(3)
    expect(Event.published.pluck(:event_type, :title, :performer)).to contain_exactly(
      [ "concert", "Midnight Tour Jakarta", "Nova Lune" ], [ "sports", "Jakarta Harimau vs Bandung Elang", nil ]
    )
    expect(Event.count).to eq(2)
    expect(TicketCategory.joins(:event).pluck("events.event_type", :name, :price_idr)).to contain_exactly(
      [ "concert", "Festival", 2_500_000 ], [ "concert", "CAT 1", 3_500_000 ], [ "concert", "CAT 3", 1_200_000 ],
      [ "sports", "Tribune", 150_000 ], [ "sports", "VIP", 750_000 ]
    )
  end

  it "puts both events on sale now, starting in 30 days" do
    seed

    expect(Event.count).to eq(2)
    Event.find_each do |event|
      expect(event.sale_starts_at).to be <= Time.current
      expect(event.sale_ends_at).to be > 1.week.from_now
      expect(event.starts_at.to_date).to eq(30.days.from_now.to_date)
    end
  end

  it "keeps the stock and orders of an earlier run" do
    seed
    customer = User.customer.first!
    category = TicketCategory.first!
    order = Orders::Reserve.call(
      customer:, event: category.event, ticket_category_id: category.id, quantity: 2, idempotency_key: "key"
    ).order

    expect { seed }.not_to change { [ category.reload.attributes, order.reload.attributes ] }
  end

  it "uses the documented passwords by default" do
    seed

    expect(User.customer.map { |user| user.authenticate("password123") }).to all(be_truthy)
    expect(User.organizer.sole.authenticate("password123")).to be_truthy
  end

  it "takes the passwords from the environment" do
    seed("DEMO_PASSWORD" => "demo-secret", "ORGANIZER_PASSWORD" => "organizer-secret")

    expect(User.customer.map { |user| user.authenticate("demo-secret") }).to all(be_truthy)
    expect(User.organizer.sole.authenticate("organizer-secret")).to be_truthy
  end

  it "creates nothing when a customer already has the organizer's email" do
    create(:user, email: "organizer@example.com")

    expect { seed }.to raise_error(/organizer@example.com exists but is not an organizer/)
    expect(User.count).to eq(1)
    expect(Event.count).to eq(0)
  end

  it "prints nothing, so no password can leak" do
    expect { seed("ORGANIZER_PASSWORD" => "organizer-secret") }.not_to output.to_stdout
  end

  context "in production" do
    before { allow(Rails).to receive(:env).and_return("production".inquiry) }

    it "creates nothing without ORGANIZER_PASSWORD" do
      [ nil, "" ].each do |password|
        expect { seed("ORGANIZER_PASSWORD" => password) }.to raise_error(/Set ORGANIZER_PASSWORD/)
      end
      expect(User.count).to eq(0)
    end

    it "seeds with ORGANIZER_PASSWORD" do
      seed("ORGANIZER_PASSWORD" => "organizer-secret")

      expect(User.organizer.sole.authenticate("organizer-secret")).to be_truthy
    end
  end

  it "requires ORGANIZER_PASSWORD when a local machine seeds a production database" do
    ActiveRecord::Base.connection_pool.internal_metadata[:environment] = "production"

    expect { seed }.to raise_error(/Set ORGANIZER_PASSWORD/)
    expect(User.count).to eq(0)
  end
end
