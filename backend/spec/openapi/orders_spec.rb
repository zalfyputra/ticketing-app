require "swagger_helper"

RSpec.describe "Orders", type: :request do
  let(:category) { create(:ticket_category) }
  let(:order) { create(:order, customer: user, ticket_category: category) }

  path "/api/v1/events/{event_id}/orders" do
    parameter name: :event_id, in: :path, schema: { type: :integer }, example: 1, description: "Event id."

    post "Order tickets" do
      tags "Orders"
      description <<~MARKDOWN
        Holds the tickets and returns the `payment_url` to pay at within 10 minutes. At most 10 requests per minute.

        Sending the same request again with the same `Idempotency-Key` returns the first order while it is pending or paid,
        so a retry never buys twice.

        A server without a Midtrans key answers 502 and gives the tickets back.
      MARKDOWN
      consumes "application/json"
      produces "application/json"
      requires_role "customer"
      parameter name: "Idempotency-Key", in: :header, required: true, getter: :idempotency_key,
        schema: { type: :string, minLength: 1, maxLength: 255 }, example: "my-first-order",
        description: "Any text that is unique per order. Change it to place another order."
      parameter name: :body, in: :body, required: true, schema: {
        type: :object, required: %i[ticket_category_id quantity],
        properties: {
          ticket_category_id: { type: :integer, format: :int64, example: 1,
            description: "Id of a category of this event, from `GET /api/v1/events/{id}`." },
          quantity: { type: :integer, minimum: 1, example: 2,
            description: "At most the event's `max_tickets_per_customer`, earlier orders included." }
        }
      }
      let(:event_id) { category.event_id }
      let(:idempotency_key) { "my-first-order" }
      let(:body) { { ticket_category_id: category.id, quantity: 2 } }

      response "201", "Ordered. Pay before `expires_at`" do
        schema body_of(ref(:Order))
        before { stub_midtrans }

        run_test! { expect(response.parsed_body.dig("data", "payment_url")).to eq(MidtransHelpers::PAYMENT_URL) }
      end

      response "200", "This key was already used for the same order, which is returned again" do
        schema body_of(ref(:Order))
        before { create(:order, customer: user, ticket_category: category, quantity: 2, idempotency_key:) }

        run_test! { expect(Order.count).to eq(1) }
      end

      not_found_response "No published event has this id, or the category is not part of it" do
        let(:body) { { ticket_category_id: create(:ticket_category).id, quantity: 2 } }
      end

      error_response "409", "Not enough tickets left",
        code: "sold_out", message: "Not enough tickets left in this category." do
        let(:category) { create(:ticket_category, available_count: 1) }
      end

      invalid = "The order is not allowed. `error.code` says why"

      error_response "422", invalid, code: "purchase_limit_exceeded",
        message: "You can buy at most 4 tickets for this event." do
        let(:body) { { ticket_category_id: category.id, quantity: 5 } }
      end

      error_response "422", invalid, code: "invalid_quantity",
        message: "Quantity must be a whole number of at least 1." do
        let(:body) { { ticket_category_id: category.id, quantity: 0 } }
      end

      error_response "422", invalid, code: "validation_failed", message: "Validation failed",
        details: { ticket_category_id: [ "must be a ticket category id" ] } do
        let(:body) { { ticket_category_id: "first", quantity: 2 } }
      end

      error_response "422", invalid, code: "sale_not_started", message: "Ticket sales have not started yet." do
        let(:category) { create(:ticket_category, event: create(:event, :not_started)) }
      end

      error_response "422", invalid, code: "sale_ended", message: "Ticket sales have ended." do
        let(:category) { create(:ticket_category, event: create(:event, :ended)) }
      end

      error_response "422", invalid, code: "idempotency_key_missing", message: "Idempotency key is required." do
        let(:idempotency_key) { "" }
      end

      error_response "422", invalid, code: "idempotency_key_invalid", message: "Idempotency key must be valid text." do
        let(:idempotency_key) { "\xFF" }
      end

      error_response "422", invalid, code: "idempotency_key_mismatch",
        message: "This idempotency key was already used for a different order." do
        before { create(:order, customer: user, ticket_category: category, quantity: 1, idempotency_key:) }
      end

      error_response "429", "Too many requests",
        code: "rate_limited", message: "Too many order requests, try again later" do
        before { 10.times { post "/api/v1/events/#{event_id}/orders", headers: auth_headers(user) } }
      end

      error_response "502", "The payment provider failed. The tickets are given back",
        code: "payment_provider_error", message: "The payment provider is unavailable, try again later." do
        before { stub_request(:post, MidtransHelpers::SNAP_URL).to_return(status: 500) }
      end
    end
  end

  path "/api/v1/orders" do
    get "List your orders" do
      tags "Orders"
      description "Newest first."
      produces "application/json"
      requires_role "customer"
      parameter "$ref" => "#/components/parameters/Page"

      response "200", "One page of orders" do
        schema page_of(:Order)
        before { order }

        run_test! { expect(response.parsed_body["data"].size).to eq(1) }
      end
    end
  end

  path "/api/v1/orders/{id}" do
    parameter name: :id, in: :path, schema: { type: :integer }, example: 1, description: "Order id."

    get "Show one of your orders" do
      tags "Orders"
      description "Includes the ticket codes once the order is paid."
      produces "application/json"
      requires_role "customer"
      let(:id) { order.id }

      response "200", "The order" do
        schema body_of(ref(:Order))
        let(:order) do
          create(:order, customer: user, status: "paid", paid_at: Time.current, payment_url: MidtransHelpers::PAYMENT_URL)
        end
        before { create(:ticket, order:) }

        run_test! { expect(response.parsed_body.dig("data", "tickets").size).to eq(1) }
      end

      not_found_response "You have no order with this id" do
        let(:id) { create(:order).id }
      end
    end
  end

  path "/api/v1/orders/{id}/cancel" do
    parameter name: :id, in: :path, schema: { type: :integer }, example: 1, description: "Order id."

    post "Cancel an unpaid order" do
      tags "Orders"
      description "Gives the held tickets back at once."
      produces "application/json"
      requires_role "customer"
      let(:category) { create(:ticket_category, quota: 10, available_count: 9) }
      let(:id) { order.id }

      response "200", "Cancelled" do
        schema body_of(ref(:Order))
        run_test! { expect(response.parsed_body.dig("data", "status")).to eq("cancelled") }
      end

      not_found_response "You have no order with this id" do
        let(:id) { create(:order).id }
      end

      error_response "409", "The order is no longer pending",
        code: "order_not_cancellable", message: "Only a pending order can be cancelled" do
        before { order.update!(status: "paid") }
      end
    end
  end
end
