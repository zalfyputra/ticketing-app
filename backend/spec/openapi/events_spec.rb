require "swagger_helper"

RSpec.describe "Events", type: :request do
  let(:event) { create(:event, performer: "Lentera Utara") }

  path "/api/v1/events" do
    get "List upcoming events" do
      tags "Events"
      description "Published events that have not started, soonest first."
      produces "application/json"
      parameter name: :event_type, in: :query, required: false, schema: { type: :string, enum: Event::TYPES },
        description: "Show only this type, for example `concert`."
      parameter "$ref" => "#/components/parameters/Page"

      response "200", "One page of events" do
        schema page_of(:Event)
        let(:event_type) { "concert" }
        before { [ event, create(:event) ] }

        run_test! { expect(response.parsed_body["data"].size).to eq(2) }
      end

      error_response "422", "The event type does not exist", code: "invalid_event_type",
        message: "Event type must be one of: concert, sports, festival, theater, conference" do
        let(:event_type) { "opera" }
      end
    end
  end

  path "/api/v1/events/{id}" do
    parameter name: :id, in: :path, schema: { type: :integer }, example: 1, description: "Event id."

    get "Show an event with its ticket categories" do
      tags "Events"
      description "Shows the price and the live `available_count` of each category."
      produces "application/json"
      let(:id) { event.id }

      response "200", "The event" do
        schema body_of(ref(:EventWithCategories))
        before { create(:ticket_category, event:) }

        run_test! { expect(response.parsed_body.dig("data", "ticket_categories").size).to eq(1) }
      end

      not_found_response "No published event has this id" do
        let(:event) { create(:event, :draft) }
      end
    end
  end
end
