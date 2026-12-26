require "rails_helper"

RSpec.describe "Organizer sales", type: :request do
  let(:organizer) { create(:user, :organizer) }
  let(:event) { create(:event, organizer:) }

  def sales
    get "/api/v1/organizer/events/#{event.id}/sales", headers: auth_headers(organizer)
    expect(response).to have_http_status(:ok)
    response.parsed_body["data"]
  end

  it "counts paid and pending orders per category" do
    vip = create(:ticket_category, event:, name: "VIP", quota: 10, available_count: 3)
    unsold = create(:ticket_category, event:, name: "Festival", quota: 50)
    create(:order, ticket_category: vip, quantity: 1, status: "paid", unit_price_idr: 200_000)
    create(:order, ticket_category: vip, quantity: 2, status: "paid")
    create(:order, ticket_category: vip, quantity: 4)
    create(:order, ticket_category: vip, quantity: 3, status: "expired")
    create(:order, ticket_category: vip, quantity: 3, status: "cancelled")
    create(:order, status: "paid")

    expect(sales).to eq("ticket_categories" => [
      { "id" => vip.id, "name" => "VIP", "quota" => 10, "sold" => 3, "held" => 4, "available" => 3,
        "revenue_idr" => 700_000 },
      { "id" => unsold.id, "name" => "Festival", "quota" => 50, "sold" => 0, "held" => 0, "available" => 50,
        "revenue_idr" => 0 }
    ])
  end

  it "is empty for an event without categories" do
    expect(sales).to eq("ticket_categories" => [])
  end

  it "reads categories and orders in one query, however many there are" do
    create_list(:ticket_category, 3, event:).each { |category| create(:order, ticket_category: category) }

    queries = []
    counter = ->(*, payload) { queries << payload[:sql] if payload[:sql].match?(/ticket_categories|orders/) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { sales }

    expect(queries.size).to eq(1)
  end
end
