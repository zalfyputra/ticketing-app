require "rails_helper"

RSpec.describe "Organizer ticket categories", type: :request do
  let(:organizer) { create(:user, :organizer) }
  let(:headers) { auth_headers(organizer) }
  let(:event) { create(:event, organizer:) }
  let(:invalid_integers) { [ "5", 5.5, 5.0, 0, -1, nil, [ 5 ], { a: 5 }, true, 10**30 ] }

  def data = response.parsed_body["data"]

  def expect_error(status, code)
    expect(response).to have_http_status(status)
    expect(response.parsed_body["error"]).to match("code" => code, "message" => String, "details" => Hash)
  end

  def expect_invalid(field)
    expect_error(:unprocessable_content, "validation_failed")
    expect(response.parsed_body.dig("error", "details")).to include(field.to_s)
  end

  describe "POST /api/v1/organizer/events/:event_id/ticket_categories" do
    let(:valid) { { name: "VIP", price_idr: 1_500_000, quota: 100 } }

    def create_category(**body)
      post "/api/v1/organizer/events/#{event.id}/ticket_categories", as: :json, headers: headers, params: body
    end

    it "creates a category with its whole quota available, whatever the body says" do
      create_category(**valid, available_count: 3, event_id: create(:event).id)

      expect(response).to have_http_status(:created)
      expect(data).to eq(
        "id" => event.ticket_categories.sole.id, "name" => "VIP", "price_idr" => 1_500_000,
        "available_count" => 100, "quota" => 100
      )
    end

    it "reports every missing field" do
      create_category

      expect_error(:unprocessable_content, "validation_failed")
      expect(response.parsed_body.dig("error", "details").keys).to contain_exactly("name", "price_idr", "quota")
    end

    it "rejects prices and quotas that are not whole numbers in range" do
      invalid_integers.each do |value|
        create_category(**valid, price_idr: value)
        expect_invalid(:price_idr)
        create_category(**valid, quota: value)
        expect_invalid(:quota)
      end
      create_category(**valid, quota: 2_147_483_648)
      expect_invalid(:quota)
      expect(TicketCategory.count).to eq(0)
    end

    it "rejects a name that is taken, empty, or not text" do
      create(:ticket_category, event:, name: "VIP")

      [ "VIP", "", nil, 5, [ "a" ], { a: "b" }, "a\0" ].each do |name|
        create_category(**valid, name:)
        expect_invalid(:name)
      end
    end
  end

  # Random text, because PostgreSQL compresses repeated characters enough to index them.
  it "rejects a name that is too long on create and update" do
    category = create(:ticket_category, event:)
    path = "/api/v1/organizer/events/#{event.id}/ticket_categories"
    name = SecureRandom.alphanumeric(20_000)

    post path, as: :json, headers: headers, params: { name:, price_idr: 1, quota: 1 }
    expect_invalid(:name)
    expect(event.ticket_categories.sole).to eq(category)

    patch "#{path}/#{category.id}", as: :json, headers: headers, params: { name: }
    expect_invalid(:name)
    expect(category.reload.name.length).to be <= 255
  end

  describe "PATCH /api/v1/organizer/events/:event_id/ticket_categories/:id" do
    let(:category) { create(:ticket_category, event:, quota: 10, available_count: 6) }

    def update_category(id: category.id, **body)
      patch "/api/v1/organizer/events/#{event.id}/ticket_categories/#{id}", as: :json, headers: headers, params: body
    end

    { 15 => 11, 10 => 6, 4 => 0 }.each do |quota, available|
      it "leaves #{available} available when the quota goes from 10 to #{quota} with 4 taken" do
        update_category(quota:)

        expect(response).to have_http_status(:ok)
        expect(data).to include("quota" => quota, "available_count" => available)
        expect(category.reload).to have_attributes(quota:, available_count: available)
      end
    end

    it "refuses a quota below the tickets already taken" do
      update_category(quota: 3)

      expect_error(:unprocessable_content, "quota_below_committed")
      expect(category.reload).to have_attributes(quota: 10, available_count: 6)
    end

    it "changes the name, price and quota together" do
      update_category(name: "VVIP", price_idr: 300_000, quota: 12, available_count: 12)

      expect(response).to have_http_status(:ok)
      expect(data).to eq(
        "id" => category.id, "name" => "VVIP", "price_idr" => 300_000, "available_count" => 8, "quota" => 12
      )
      expect(category.reload).to have_attributes(name: "VVIP", price_idr: 300_000, available_count: 8, quota: 12)
    end

    it "changes nothing when any part is invalid" do
      create(:ticket_category, event:, name: "Taken")
      bodies = { name: "Taken", price_idr: 0, quota: 3 }.map do |field, value|
        { name: "VVIP", price_idr: 300_000, quota: 12, field => value }
      end

      bodies.each do |body|
        expect { update_category(**body) }.not_to change { category.reload.attributes }
        expect(response).to have_http_status(:unprocessable_content)
      end
    end

    it "rejects prices and quotas that are not whole numbers in range" do
      %i[price_idr quota].product(invalid_integers).each do |field, value|
        expect { update_category(field => value) }.not_to change { category.reload.attributes }
        expect_invalid(field)
      end
    end

    it "keeps the price of existing orders" do
      order = create(:order, ticket_category: category, quantity: 2)
      update_category(price_idr: 900_000)

      expect(data).to include("price_idr" => 900_000)
      expect(order.reload).to have_attributes(unit_price_idr: 250_000, total_idr: 500_000)
    end

    it "gives 404 for a category of another event, even an own one" do
      other = create(:ticket_category, event: create(:event, organizer:))

      [ other.id, 0, "99999999999999999999" ].each do |id|
        update_category(id:, price_idr: 1)
        expect_error(:not_found, "not_found")
      end
      expect(other.reload.price_idr).to eq(250_000)
    end
  end
end
