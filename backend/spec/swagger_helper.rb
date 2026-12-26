require "rails_helper"

# Describes the API document that `RAILS_ENV=test bin/rails rswag:specs:swaggerize` writes to swagger/.
# Keep every value fixed: CI fails when the generated file differs from the committed one.

id = { type: :integer, format: :int64, example: 1 }
text = { type: :string, minLength: 1, maxLength: 255 }
time = { type: :string, format: :"date-time", description: "ISO 8601 time." }
rupiah = { type: :integer, format: :int64, description: "Whole rupiah." }
count = { type: :integer, minimum: 0 }

# A response object: every field is always present, and nothing else is.
object = ->(properties) { { type: :object, required: properties.keys, additionalProperties: false, properties: } }
list_of = ->(name) { { type: :array, items: { "$ref": "#/components/schemas/#{name}" } } }

# What an event shows and what an organizer sends share these.
event_details = {
  title: text.merge(example: "Lentera Utara: Night of Lights"),
  event_type: { type: :string, enum: Event::TYPES, example: "concert" },
  performer: { type: :string, nullable: true, maxLength: 255, example: "Lentera Utara",
    description: "Artist, or teams such as \"Rajawali Biru vs Samudra Merah\". Null when there is none." },
  venue: text.merge(example: "Nusantara Arena"),
  city: text.merge(example: "Jakarta"),
  starts_at: time.merge(example: "2030-08-17T19:00:00.000+07:00",
    description: "ISO 8601 time. Not before `sale_ends_at`."),
  sale_starts_at: time.merge(example: "2026-01-01T10:00:00.000+07:00"),
  sale_ends_at: time.merge(example: "2030-08-17T12:00:00.000+07:00",
    description: "ISO 8601 time. After `sale_starts_at`.")
}
purchase_limit = { type: :integer, minimum: 1, maximum: ApplicationRecord::MAX_INTEGER, example: 4,
  description: "Most tickets one customer can hold or own for this event." }
event = { id:, **event_details,
  status: { type: :string, enum: Event.statuses.keys, example: "published", description: "Only published events are public." },
  max_tickets_per_customer: purchase_limit }
event_changes = { **event_details, max_tickets_per_customer: purchase_limit }
event_input = { **event_changes, max_tickets_per_customer: purchase_limit.merge(default: 4) }

category_name = text.merge(example: "Festival")
category_price = rupiah.merge(minimum: 1, maximum: TicketCategory::MAX_PRICE_IDR, example: 750_000,
  description: "Price of one ticket in whole rupiah.")
category_quota = { type: :integer, minimum: 1, maximum: ApplicationRecord::MAX_INTEGER, example: 500,
  description: "Total tickets in this category." }
category = { id:, name: category_name, price_idr: category_price,
  available_count: count.merge(example: 500, description: "Tickets not held and not sold.") }
category_input = { name: category_name, price_idr: category_price, quota: category_quota }

RSpec.configure do |config|
  config.openapi_root = Rails.root.join("swagger").to_s
  config.openapi_format = :yaml
  config.openapi_specs = {
    "v1/swagger.yaml" => {
      openapi: "3.0.3",
      info: {
        title: "Event Ticketing API",
        version: "v1",
        description: <<~MARKDOWN
          Sells event tickets without overselling. An order holds its tickets while the customer pays, which must happen within 10 minutes.

          **Try it**

          1. Run `POST /api/v1/registrations` to sign up, or `POST /api/v1/session` to log in.
          2. Copy `data.token` from the response, click **Authorize**, and paste it.
          3. Run `GET /api/v1/events`, then `GET /api/v1/events/{id}` to see the ticket categories of an event.
          4. Run `POST /api/v1/events/{event_id}/orders` with a category id and any unique `Idempotency-Key`.
          5. Open `payment_url` from the response to pay in the Midtrans sandbox.

          Signing up always creates a customer. The Organizer endpoints need an organizer account, which the API cannot create.

          **Conventions**

          - Money is a whole number of rupiah, in fields that end in `_idr`. Times are ISO 8601.
          - Success bodies are `{ "data": ... }`. Lists add `meta` and have #{Pagination::PER_PAGE} items per page.
          - Error bodies are `{ "error": { "code", "message", "details" } }`. Use `code` in programs. Malformed JSON gets a 400 `bad_request`.
        MARKDOWN
      },
      servers: [ { url: "/", description: "This server" } ],
      tags: [
        { name: "Auth", description: "Sign up, log in, and log out" },
        { name: "Events", description: "Browse published events. No token needed" },
        { name: "Orders", description: "Buy tickets as a customer" },
        { name: "Organizer", description: "Manage your own events as an organizer" },
        { name: "Webhooks", description: "Called by Midtrans, not by API users" }
      ],
      paths: {},
      components: {
        securitySchemes: {
          bearerAuth: { type: :http, scheme: :bearer, description: "The `token` from signing up or logging in." }
        },
        parameters: {
          Page: { name: :page, in: :query, required: false, example: 1, description: "Page number.",
            schema: { type: :integer, minimum: Pagination::PAGES.min, maximum: Pagination::PAGES.max, default: 1 } }
        },
        schemas: {
          Error: object.(
            error: object.(
              code: { type: :string, example: "not_found", description: "Stable, for programs." },
              message: { type: :string, example: "Not found", description: "For people. The wording may change." },
              details: { type: :object, example: {}, description: "Messages per invalid field. Often empty.",
                additionalProperties: { type: :array, items: { type: :string } } }
            )
          ),
          Meta: object.(
            page: { type: :integer, minimum: 1, example: 1 },
            per_page: { type: :integer, example: Pagination::PER_PAGE },
            total: count.merge(example: 1, description: "Items on all pages together.")
          ),
          User: object.(
            id:,
            name: { type: :string, example: "Sari Wulandari" },
            email: { type: :string, format: :email, example: "sari@example.com" },
            role: { type: :string, enum: User.roles.keys, example: "customer" }
          ),
          Session: object.(
            user: { "$ref": "#/components/schemas/User" },
            token: { type: :string, example: "your-token", description: "Bearer token. Paste it into Authorize." },
            expires_at: time.merge(example: "2030-01-31T10:00:00.000+07:00",
              description: "ISO 8601 time, #{Session::LIFETIME.in_days.to_i} days after login.")
          ),
          Event: object.(event),
          EventWithCategories: object.({ **event, ticket_categories: list_of.(:TicketCategory) }),
          OrganizerEventWithCategories: object.({ **event, ticket_categories: list_of.(:OrganizerTicketCategory) }),
          EventInput: { type: :object, required: event_details.keys - [ :performer ], properties: event_input },
          EventChanges: { type: :object, properties: event_changes, example: { venue: "Teater Cakrawala", city: "Bandung" },
            description: "Send only the fields to change." },
          TicketCategory: object.(category),
          OrganizerTicketCategory: object.({ **category, quota: category_quota }),
          TicketCategoryInput: { type: :object, required: category_input.keys, properties: category_input },
          TicketCategoryChanges: { type: :object, properties: category_input, example: { price_idr: 800_000, quota: 600 },
            description: "Send only the fields to change." },
          Order: object.(
            id:,
            status: { type: :string, enum: Order.statuses.keys, example: "pending" },
            quantity: { type: :integer, minimum: 1, example: 2 },
            unit_price_idr: rupiah.merge(example: 750_000, description: "Price of one ticket when ordered, in whole rupiah."),
            total_idr: rupiah.merge(example: 1_500_000, description: "`unit_price_idr` times `quantity`, in whole rupiah."),
            expires_at: time.merge(example: "2030-08-01T10:10:00.000+07:00",
              description: "ISO 8601 time when payment closes. An unpaid order gives its tickets back 2 minutes later."),
            paid_at: time.merge(nullable: true, example: nil, description: "ISO 8601 time. Null until paid."),
            payment_url: { type: :string, nullable: true, example: "https://payments.example.com/your-order",
              description: "Midtrans payment page. Null while the page is still being created, and once the order is not pending." },
            event: object.(id:, title: event[:title], starts_at: time.merge(example: event.dig(:starts_at, :example)),
              venue: event[:venue], city: event[:city]),
            ticket_category: object.(id:, name: category_name),
            tickets: { type: :array, example: [], description: "One per ticket bought. Empty until paid.",
              items: object.(code: { type: :string, example: "TKT-EXAMPLE", description: "Shown at the entrance." }) }
          ),
          Sales: object.(ticket_categories: list_of.(:CategorySales)),
          CategorySales: object.(
            id:,
            name: category_name,
            quota: category_quota,
            sold: count.merge(example: 120, description: "Tickets in paid orders."),
            held: count.merge(example: 5, description: "Tickets in pending orders."),
            available: count.merge(example: 375, description: "Tickets not held and not sold."),
            revenue_idr: rupiah.merge(minimum: 0, example: 90_000_000, description: "Total of paid orders in whole rupiah.")
          )
        }
      }
    }
  }
end
