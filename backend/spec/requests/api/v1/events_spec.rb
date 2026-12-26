require "rails_helper"

RSpec.describe "Events", type: :request do
  def ids = response.parsed_body["data"].pluck("id")

  describe "GET /api/v1/events" do
    it "lists upcoming published events, soonest first, without login" do
      later = create(:event, starts_at: 20.days.from_now)
      sooner = create(:event, starts_at: 10.days.from_now)
      create(:event, :draft)
      create(:event, :ended, starts_at: 1.hour.ago)

      get "/api/v1/events"

      expect(response).to have_http_status(:ok)
      expect(ids).to eq([ sooner.id, later.id ])
      expect(response.parsed_body["meta"]).to eq("page" => 1, "per_page" => 20, "total" => 2)
    end

    it "shows the public columns only" do
      create(:event)

      get "/api/v1/events"

      expect(response.parsed_body["data"].first.keys).to contain_exactly(
        "id", "title", "event_type", "performer", "venue", "city", "starts_at", "sale_starts_at", "sale_ends_at",
        "status", "max_tickets_per_customer"
      )
    end

    it "filters by event type" do
      sports = create(:event, event_type: "sports")
      create(:event, event_type: "concert")

      get "/api/v1/events", params: { event_type: "sports" }

      expect(ids).to eq([ sports.id ])
      expect(response.parsed_body.dig("meta", "total")).to eq(1)
    end

    [ "opera", "", [ "sports" ], { a: "sports" } ].each do |type|
      it "rejects the event type #{type.inspect}" do
        get "/api/v1/events", params: { event_type: type }

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body.dig("error", "code")).to eq("invalid_event_type")
      end
    end

    it "pages through events that start at the same time without repeats" do
      starts_at = 14.days.from_now
      events = Array.new(21) { create(:event, starts_at:) }

      get "/api/v1/events"
      first_page = ids
      get "/api/v1/events", params: { page: 2 }

      expect(first_page.size).to eq(20)
      expect(first_page + ids).to eq(events.map(&:id))
      expect(response.parsed_body["meta"]).to eq("page" => 2, "per_page" => 20, "total" => 21)
    end

    {
      "0" => 1, "-3" => 1, "abc" => 1, [ "2" ] => 1, { a: "2" } => 1, "99999999999999999999" => 10_000
    }.each do |page, used|
      it "answers page=#{page.inspect} with page #{used}" do
        get "/api/v1/events", params: { page: page }

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body.dig("meta", "page")).to eq(used)
      end
    end
  end

  describe "GET /api/v1/events/:id" do
    it "includes the ticket categories" do
      event = create(:event)
      category = create(:ticket_category, event:, name: "CAT 1", price_idr: 350_000, quota: 10, available_count: 7)

      get "/api/v1/events/#{event.id}"

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["data"]).to include("id" => event.id, "title" => event.title)
      expect(response.parsed_body["data"]).not_to include("organizer_id")
      expect(response.parsed_body.dig("data", "ticket_categories")).to eq(
        [ { "id" => category.id, "name" => "CAT 1", "price_idr" => 350_000, "available_count" => 7 } ]
      )
    end

    it "gives 404 for a draft and for an unknown id" do
      [ create(:event, :draft).id, 0, "99999999999999999999" ].each do |id|
        get "/api/v1/events/#{id}"

        expect(response).to have_http_status(:not_found)
        expect(response.parsed_body.dig("error", "code")).to eq("not_found")
      end
    end
  end
end
