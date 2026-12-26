require "swagger_helper"

RSpec.describe "Organizer", type: :request do
  let(:event) { create(:event, organizer: user) }
  let(:category) { create(:ticket_category, event:, name: "Festival", quota: 10, available_count: 6) }

  path "/api/v1/organizer/events" do
    get "List your events" do
      tags "Organizer"
      description "Drafts included, newest first."
      produces "application/json"
      requires_role "organizer"
      parameter "$ref" => "#/components/parameters/Page"

      response "200", "One page of events" do
        schema page_of(:Event)
        before { event }

        run_test! { expect(response.parsed_body["data"].size).to eq(1) }
      end
    end

    post "Create a draft event" do
      tags "Organizer"
      description "The event stays private until you publish it. Times without an offset are Jakarta time."
      consumes "application/json"
      produces "application/json"
      requires_role "organizer"
      parameter name: :body, in: :body, required: true, schema: ref(:EventInput)
      let(:body) { documented_example(:EventInput) }

      response "201", "Created" do
        schema body_of(ref(:Event))
        run_test! { expect(response.parsed_body["data"]).to include("status" => "draft", **body.stringify_keys) }
      end

      error_response "422", "A field is invalid", code: "validation_failed", message: "Validation failed",
        details: { sale_ends_at: [ "is not a real date and time" ] } do
        before { body[:sale_ends_at] = "2030-02-30T12:00:00+07:00" }
      end
    end
  end

  path "/api/v1/organizer/events/{id}" do
    parameter name: :id, in: :path, schema: { type: :integer }, example: 1, description: "Event id."
    let(:id) { event.id }

    get "Show one of your events" do
      tags "Organizer"
      description "Shows each category with its `quota`."
      produces "application/json"
      requires_role "organizer"

      response "200", "The event" do
        schema body_of(ref(:OrganizerEventWithCategories))
        before { category }

        run_test! { expect(response.parsed_body.dig("data", "ticket_categories").size).to eq(1) }
      end

      not_found_response("You have no event with this id") { let(:id) { create(:event).id } }
    end

    patch "Change an event" do
      tags "Organizer"
      description "Changes only the fields you send. Published events can change too."
      consumes "application/json"
      produces "application/json"
      requires_role "organizer"
      parameter name: :body, in: :body, required: true, schema: ref(:EventChanges)
      let(:body) { documented_example(:EventChanges) }

      response "200", "Changed" do
        schema body_of(ref(:Event))
        run_test! { expect(response.parsed_body["data"]).to include(body.stringify_keys) }
      end

      not_found_response("You have no event with this id") { let(:id) { create(:event).id } }

      error_response "422", "A field is invalid", code: "validation_failed", message: "Validation failed",
        details: { title: [ "can't be blank" ] } do
        let(:body) { { title: "" } }
      end
    end
  end

  path "/api/v1/organizer/events/{id}/publish" do
    parameter name: :id, in: :path, schema: { type: :integer }, example: 1, description: "Event id."

    post "Publish an event" do
      tags "Organizer"
      description "Makes the event public. Add a ticket category first. Repeating it changes nothing."
      produces "application/json"
      requires_role "organizer"
      let(:event) { create(:event, :draft, organizer: user) }
      let(:id) { event.id }

      response "200", "Published" do
        schema body_of(ref(:Event))
        before { category }

        run_test! { expect(response.parsed_body.dig("data", "status")).to eq("published") }
      end

      not_found_response("You have no event with this id") { let(:id) { create(:event).id } }

      error_response "422", "The event has no ticket category",
        code: "event_has_no_categories", message: "Add a ticket category before publishing."
    end
  end

  path "/api/v1/organizer/events/{event_id}/ticket_categories" do
    parameter name: :event_id, in: :path, schema: { type: :integer }, example: 1, description: "Event id."

    post "Add a ticket category" do
      tags "Organizer"
      description "All tickets of a new category are available."
      consumes "application/json"
      produces "application/json"
      requires_role "organizer"
      parameter name: :body, in: :body, required: true, schema: ref(:TicketCategoryInput)
      let(:event_id) { event.id }
      let(:body) { documented_example(:TicketCategoryInput) }

      response "201", "Added" do
        schema body_of(ref(:OrganizerTicketCategory))
        run_test! { expect(response.parsed_body["data"]).to include("available_count" => 500, **body.stringify_keys) }
      end

      not_found_response("You have no event with this id") { let(:event_id) { create(:event).id } }

      error_response "422", "A field is invalid", code: "validation_failed", message: "Validation failed",
        details: { name: [ "has already been taken" ] } do
        before { category }
      end
    end
  end

  path "/api/v1/organizer/events/{event_id}/ticket_categories/{id}" do
    parameter name: :event_id, in: :path, schema: { type: :integer }, example: 1, description: "Event id."
    parameter name: :id, in: :path, schema: { type: :integer }, example: 1, description: "Ticket category id."

    patch "Change a ticket category" do
      tags "Organizer"
      description "Changes only the fields you send. A new `quota` moves `available_count` by the same amount. " \
        "Existing orders keep their price."
      consumes "application/json"
      produces "application/json"
      requires_role "organizer"
      parameter name: :body, in: :body, required: true, schema: ref(:TicketCategoryChanges)
      let(:event_id) { event.id }
      let(:id) { category.id }
      let(:body) { documented_example(:TicketCategoryChanges) }

      response "200", "Changed" do
        schema body_of(ref(:OrganizerTicketCategory))
        run_test! { expect(response.parsed_body["data"]).to include("available_count" => 596, **body.stringify_keys) }
      end

      not_found_response("Your event has no category with this id") { let(:id) { create(:ticket_category).id } }

      error_response "422", "The quota is below the tickets held or sold, or a field is invalid",
        code: "quota_below_committed", message: "Quota cannot go below the 4 tickets already held or sold." do
        let(:body) { { quota: 3 } }
      end

      error_response "422", "The quota is below the tickets held or sold, or a field is invalid",
        code: "validation_failed", message: "Validation failed",
        details: { price_idr: [ "must be a whole number" ] } do
        let(:body) { { price_idr: "800000" } }
      end
    end
  end

  path "/api/v1/organizer/events/{id}/sales" do
    parameter name: :id, in: :path, schema: { type: :integer }, example: 1, description: "Event id."

    get "Show sales per ticket category" do
      tags "Organizer"
      description "Counts sold, held and available tickets, and the revenue in rupiah."
      produces "application/json"
      requires_role "organizer"
      let(:id) { event.id }

      response "200", "Sales of the event" do
        schema body_of(ref(:Sales))
        before { create(:order, ticket_category: category, quantity: 4, status: "paid") }

        run_test! { expect(response.parsed_body.dig("data", "ticket_categories").size).to eq(1) }
      end

      not_found_response("You have no event with this id") { let(:id) { create(:event).id } }
    end
  end
end
