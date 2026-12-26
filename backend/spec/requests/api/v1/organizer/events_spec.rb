require "rails_helper"

RSpec.describe "Organizer events", type: :request do
  let(:organizer) { create(:user, :organizer) }
  let(:headers) { auth_headers(organizer) }

  def data = response.parsed_body["data"]

  def expect_error(status, code)
    expect(response).to have_http_status(status)
    expect(response.parsed_body["error"]).to match("code" => code, "message" => String, "details" => Hash)
  end

  def expect_invalid(field)
    expect_error(:unprocessable_content, "validation_failed")
    expect(response.parsed_body.dig("error", "details")).to include(field.to_s)
  end

  # Every verb and path under /organizer, read from the router so that new routes are covered too.
  def organizer_requests(event, category)
    routes = Rails.application.routes.routes.select { |route| route.path.spec.to_s.start_with?("/api/v1/organizer") }
    routes.map do |route|
      ids = { id: route.defaults[:controller].end_with?("ticket_categories") ? category.id : event.id, event_id: event.id }
      [ route.verb.downcase.to_sym, route.format(ids.slice(*route.required_parts)) ]
    end
  end

  let(:invalid_integers) { [ "5", 5.5, 5.0, 0, -1, nil, [ 5 ], { a: 5 }, true, 2_147_483_648, 10**30 ] }

  describe "access" do
    let(:event) { create(:event, :draft, organizer:) }
    let(:category) { create(:ticket_category, event:) }

    it "covers all organizer routes in the checks below" do
      base = "/api/v1/organizer/events"
      expect(organizer_requests(event, category)).to contain_exactly(
        [ :get, base ], [ :post, base ], [ :get, "#{base}/#{event.id}" ],
        [ :patch, "#{base}/#{event.id}" ], [ :put, "#{base}/#{event.id}" ],
        [ :post, "#{base}/#{event.id}/publish" ], [ :get, "#{base}/#{event.id}/sales" ],
        [ :post, "#{base}/#{event.id}/ticket_categories" ],
        [ :patch, "#{base}/#{event.id}/ticket_categories/#{category.id}" ],
        [ :put, "#{base}/#{event.id}/ticket_categories/#{category.id}" ]
      )
    end

    it "rejects customers and logged-out callers on every route" do
      customer = auth_headers(create(:user))

      organizer_requests(event, category).each do |verb, path|
        public_send(verb, path)
        expect_error(:unauthorized, "unauthenticated")

        public_send(verb, path, headers: customer)
        expect_error(:forbidden, "forbidden")
      end
      expect(event.reload).to be_draft
    end

    it "gives 404 for another organizer's event on every route that names one" do
      stranger = auth_headers(create(:user, :organizer))
      requests = organizer_requests(event, category).select { |_, path| path.include?("/events/") }
      body = { title: "Taken", name: "Taken", price_idr: 1, quota: 1 }

      requests.each do |verb, path|
        public_send(verb, path, headers: stranger, params: (body unless verb == :get), as: (:json unless verb == :get))
        expect_error(:not_found, "not_found")
      end
      expect(event.reload).to have_attributes(status: "draft", title: "Konser Akbar")
      expect(event.ticket_categories.sole).to have_attributes(name: category.name, quota: 10)
    end

    it "does not let an organizer buy tickets" do
      post "/api/v1/events/#{event.id}/orders", headers: headers.merge("Idempotency-Key" => "key"), as: :json,
        params: { ticket_category_id: category.id, quantity: 1 }

      expect_error(:forbidden, "forbidden")
      expect(Order.count).to eq(0)
    end
  end

  describe "GET /api/v1/organizer/events" do
    it "lists own drafts and published events, newest first" do
      draft = create(:event, :draft, organizer:)
      published = create(:event, organizer:)
      create(:event)

      get "/api/v1/organizer/events", headers: headers

      expect(response).to have_http_status(:ok)
      expect(data.pluck("id", "status")).to eq([ [ published.id, "published" ], [ draft.id, "draft" ] ])
      expect(response.parsed_body["meta"]).to eq("page" => 1, "per_page" => 20, "total" => 2)
    end
  end

  describe "GET /api/v1/organizer/events/:id" do
    it "shows a draft with its categories and their quotas" do
      event = create(:event, :draft, organizer:)
      category = create(:ticket_category, event:, name: "VIP", quota: 10, available_count: 7)

      get "/api/v1/organizer/events/#{event.id}", headers: headers

      expect(response).to have_http_status(:ok)
      expect(data).to include("id" => event.id, "status" => "draft", "ticket_categories" => [
        { "id" => category.id, "name" => "VIP", "price_idr" => 250_000, "available_count" => 7, "quota" => 10 }
      ])
    end
  end

  describe "POST /api/v1/organizer/events" do
    let(:valid) do
      {
        title: "Persija vs Persib", event_type: "sports", performer: "Persija", venue: "JIS", city: "Jakarta",
        sale_starts_at: "2027-01-01T10:00:00+07:00", sale_ends_at: "2027-01-31T10:00", starts_at: "2027-02-01",
        max_tickets_per_customer: 6
      }
    end

    def create_event(**body) = post("/api/v1/organizer/events", as: :json, headers: headers, params: body)

    it "creates a draft owned by the caller, whatever the body says" do
      create_event(**valid, status: "published", organizer_id: create(:user, :organizer).id)

      expect(response).to have_http_status(:created)
      event = organizer.events.sole
      expect(event).to be_draft
      expect(data).to eq(EventSerializer.call(event).as_json)
      expect(data).to include(
        "title" => "Persija vs Persib", "event_type" => "sports", "performer" => "Persija", "status" => "draft",
        "sale_starts_at" => "2027-01-01T10:00:00.000+07:00", "sale_ends_at" => "2027-01-31T10:00:00.000+07:00",
        "starts_at" => "2027-02-01T00:00:00.000+07:00", "max_tickets_per_customer" => 6
      )
    end

    it "defaults to 4 tickets per customer" do
      create_event(**valid.except(:max_tickets_per_customer))

      expect(data).to include("max_tickets_per_customer" => 4)
    end

    it "reports every missing field" do
      create_event

      expect_error(:unprocessable_content, "validation_failed")
      expect(response.parsed_body.dig("error", "details").keys).to contain_exactly(
        "title", "event_type", "venue", "city", "starts_at", "sale_starts_at", "sale_ends_at"
      )
    end

    it "rejects ticket limits that are not whole numbers the column can hold" do
      invalid_integers.each do |value|
        create_event(**valid, max_tickets_per_customer: value)
        expect_invalid(:max_tickets_per_customer)
      end
      expect(Event.count).to eq(0)
    end

    [
      "", "soon", "Monday", "10", "2027-02-30", "2027-13-01T10:00:00Z", "2027-02-01T25:00:00Z",
      "2027-02-01T10:00:00+99:00", "2027-02-01T10:00:00.#{"1" * 200}Z", "99999999-01-01", "2027-02-01\0", 1_800_000_000, nil, [ "2027-02-01" ], { a: 1 }, true
    ].each do |value|
      it "rejects the date #{value.inspect}" do
        %i[starts_at sale_starts_at sale_ends_at].each do |field|
          create_event(**valid, field => value)
          expect_invalid(field)
        end
      end
    end

    [ "webinar", "", nil, 5, [ "sports" ], { a: "sports" } ].each do |value|
      it "rejects the event type #{value.inspect}" do
        create_event(**valid, event_type: value)
        expect_invalid(:event_type)
      end
    end

    it "rejects text of the wrong type" do
      %i[title performer venue city].product([ 5, [ "a" ], { a: "b" }, "a\0" ]).each do |field, value|
        create_event(**valid, field => value)
        expect_invalid(field)
      end
    end

    it "rejects text that is too long" do
      %i[title performer venue city].each do |field|
        create_event(**valid, field => SecureRandom.alphanumeric(20_000))
        expect_invalid(field)
      end
    end

    it "rejects dates in the wrong order" do
      create_event(**valid, sale_ends_at: "2027-03-01")
      expect_invalid(:starts_at)
    end
  end

  describe "PATCH /api/v1/organizer/events/:id" do
    let(:event) { create(:event, organizer:) }

    def update_event(**body) = patch("/api/v1/organizer/events/#{event.id}", as: :json, headers: headers, params: body)

    it "changes the details of a published event but not its status" do
      update_event(venue: "JIS", status: "draft")

      expect(response).to have_http_status(:ok)
      expect(data).to include("venue" => "JIS", "title" => "Konser Akbar", "status" => "published")
      expect(event.reload).to have_attributes(venue: "JIS", status: "published")
    end

    it "does not publish a draft" do
      event.draft!
      update_event(status: "published")

      expect(response).to have_http_status(:ok)
      expect(event.reload).to be_draft
    end

    it "clears the performer" do
      event.update!(performer: "Raisa")
      update_event(performer: nil)

      expect(data).to include("performer" => nil)
    end

    it "changes nothing when any field is invalid" do
      { starts_at: "soon", event_type: "webinar", max_tickets_per_customer: "5", title: "" }.each do |field, value|
        expect { update_event(venue: "JIS", field => value) }.not_to change { event.reload.attributes }
        expect_invalid(field)
      end
    end
  end

  describe "POST /api/v1/organizer/events/:id/publish" do
    let(:event) { create(:event, :draft, organizer:) }

    def publish = post("/api/v1/organizer/events/#{event.id}/publish", headers: headers)

    it "refuses an event without categories" do
      publish

      expect_error(:unprocessable_content, "event_has_no_categories")
      expect(event.reload).to be_draft
    end

    it "publishes, and answers the same when repeated" do
      create(:ticket_category, event:)

      2.times do
        publish
        expect(response).to have_http_status(:ok)
        expect(data).to include("id" => event.id, "status" => "published")
      end
      expect(event.reload).to be_published
    end
  end
end
