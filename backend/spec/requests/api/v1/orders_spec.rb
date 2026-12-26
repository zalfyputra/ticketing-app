require "rails_helper"

RSpec.describe "Orders", type: :request do
  let(:customer) { create(:user) }
  let(:headers) { auth_headers(customer) }
  let(:category) { create(:ticket_category, quota: 10) }
  let(:event) { category.event }

  def buy(key: "key-1", event_id: event.id, headers: self.headers, **body)
    post "/api/v1/events/#{event_id}/orders", as: :json, headers: headers.merge("Idempotency-Key" => key),
      params: { ticket_category_id: category.id, quantity: 2 }.merge(body)
  end

  def data = response.parsed_body["data"]

  def expect_error(status, code)
    expect(response).to have_http_status(status)
    expect(response.parsed_body["error"]).to match("code" => code, "message" => String, "details" => Hash)
  end

  def count_queries(&)
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &)
    count
  end

  describe "POST /api/v1/events/:id/orders" do
    it "creates a pending order with a payment page" do
      freeze_time
      stub_midtrans

      buy

      expect(response).to have_http_status(:created)
      expect(data).to eq(
        "id" => Order.sole.id, "status" => "pending", "quantity" => 2,
        "unit_price_idr" => 250_000, "total_idr" => 500_000,
        "expires_at" => 10.minutes.from_now.as_json, "paid_at" => nil,
        "payment_url" => MidtransHelpers::PAYMENT_URL,
        "event" => {
          "id" => event.id, "title" => event.title, "starts_at" => event.reload.starts_at.as_json,
          "venue" => event.venue, "city" => event.city
        },
        "ticket_category" => { "id" => category.id, "name" => category.name },
        "tickets" => []
      )
      expect(Order.sole.payment_url).to eq(MidtransHelpers::PAYMENT_URL)
      expect(category.reload.available_count).to eq(8)
    end

    it "returns the same order for a repeated request and calls Midtrans once" do
      request = stub_midtrans
      buy
      first = data

      buy

      expect(response).to have_http_status(:ok)
      expect(data).to eq(first)
      expect(request).to have_been_requested.once
    end

    it "returns the order without calling Midtrans while the first request has no payment page yet" do
      request = stub_midtrans
      order = create(:order, customer:, ticket_category: category, quantity: 2, idempotency_key: "key-1")

      buy

      expect(response).to have_http_status(:ok)
      expect(data).to include("id" => order.id, "payment_url" => nil)
      expect(request).not_to have_been_requested
    end

    it "calls Midtrans outside any database transaction" do
      outside = ActiveRecord::Base.connection.open_transactions
      during = nil
      stub_midtrans.with { during = ActiveRecord::Base.connection.open_transactions }

      buy

      expect(response).to have_http_status(:created)
      expect(during).to eq(outside)
    end

    it "keeps the status of an order that expired while Midtrans was answering" do
      stub_midtrans.with { Orders::Release.call(Order.sole, to: "expired") }

      buy

      expect(response).to have_http_status(:created)
      expect(data).to include("status" => "expired", "payment_url" => nil)
      expect(Order.sole).to be_expired
      expect(category.reload.available_count).to eq(10)
    end

    it "cancels the order when Midtrans fails, and a retry with the same key makes a new one" do
      stub_request(:post, MidtransHelpers::SNAP_URL).to_return(status: 500, body: "raw-detail")
      buy

      expect_error(:bad_gateway, "payment_provider_error")
      expect(response.body).not_to include("raw-detail")
      failed = Order.sole
      expect(failed).to be_cancelled
      expect(category.reload.available_count).to eq(10)

      stub_midtrans
      buy

      expect(response).to have_http_status(:created)
      expect(data["id"]).not_to eq(failed.id)
      expect(category.reload.available_count).to eq(8)
    end

    [ nil, "abc", "1x", "", "1\n", -1, 1.5, true, [ 1 ], { id: 1 }, "1\0" ].each do |id|
      it "rejects the ticket category id #{id.inspect}" do
        buy(ticket_category_id: id)

        expect_error(:unprocessable_content, "validation_failed")
        expect(response.parsed_body.dig("error", "details")).to have_key("ticket_category_id")
      end
    end

    it "accepts the ticket category id as a numeric string" do
      stub_midtrans
      buy(ticket_category_id: category.id.to_s)
      expect(response).to have_http_status(:created)
    end

    it "gives 404 for a ticket category of another event or out of range" do
      [ create(:ticket_category).id, 10**30 ].each do |id|
        buy(ticket_category_id: id)
        expect_error(:not_found, "not_found")
      end
    end

    [ nil, "2", 2.5, 0, -1, [ 2 ], { a: 2 } ].each do |quantity|
      it "rejects the quantity #{quantity.inspect}" do
        buy(quantity:)
        expect_error(:unprocessable_content, "invalid_quantity")
      end
    end

    [ [ 2 ], { a: 2 } ].each do |quantity|
      it "rejects a replay with the quantity #{quantity.inspect}" do
        create(:order, customer:, ticket_category: category, quantity: 2, idempotency_key: "key-1")
        buy(quantity:)
        expect_error(:unprocessable_content, "idempotency_key_mismatch")
      end
    end

    it "requires an idempotency key" do
      buy(key: nil)
      expect_error(:unprocessable_content, "idempotency_key_missing")
    end

    it "rejects an idempotency key that PostgreSQL cannot store" do
      [ "\xFF", "a\0b" ].each do |key|
        buy(key:)
        expect_error(:unprocessable_content, "idempotency_key_invalid")
      end
    end

    it "gives 404 for a draft event, even without a key" do
      event.draft!
      buy(key: nil)
      expect_error(:not_found, "not_found")
    end

    it "gives 409 when tickets run out" do
      category.update!(available_count: 1)
      buy
      expect_error(:conflict, "sold_out")
    end

    it "is only for logged-in customers" do
      buy(headers: {})
      expect_error(:unauthorized, "unauthenticated")

      buy(headers: auth_headers(create(:user, :organizer)))
      expect_error(:forbidden, "forbidden")
    end

    it "allows each customer 10 requests a minute" do
      stub_midtrans
      10.times { buy }
      expect(response).to have_http_status(:ok)

      buy
      expect_error(:too_many_requests, "rate_limited")

      buy(headers: auth_headers(create(:user)))
      expect(response).to have_http_status(:created)
    end
  end

  describe "GET /api/v1/orders" do
    it "lists the customer's own orders, newest first" do
      older = create(:order, customer:, created_at: 1.hour.ago)
      newer = create(:order, customer:)
      create(:order)

      get "/api/v1/orders", headers: headers

      expect(response).to have_http_status(:ok)
      expect(data.pluck("id")).to eq([ newer.id, older.id ])
      expect(response.parsed_body["meta"]).to eq("page" => 1, "per_page" => 20, "total" => 2)
    end

    it "is paginated" do
      create_list(:order, 21, customer:, ticket_category: category)

      get "/api/v1/orders", headers: headers, params: { page: 2 }

      expect(data.size).to eq(1)
      expect(response.parsed_body["meta"]).to eq("page" => 2, "per_page" => 20, "total" => 21)
    end

    it "runs the same number of queries however many orders there are" do
      create(:order, customer:).then { |order| create_list(:ticket, 2, order:) }
      headers
      one = count_queries { get "/api/v1/orders", headers: headers }
      create_list(:order, 3, customer:).each { |order| create_list(:ticket, 2, order:) }

      expect(count_queries { get "/api/v1/orders", headers: headers }).to eq(one)
      expect(data.size).to eq(4)
    end
  end

  describe "GET /api/v1/orders/:id" do
    it "shows the customer's own order" do
      order = create(:order, customer:)

      get "/api/v1/orders/#{order.id}", headers: headers

      expect(response).to have_http_status(:ok)
      expect(data["id"]).to eq(order.id)
      expect(data["tickets"]).to eq([])
    end

    it "shows the ticket codes of a paid order, and nothing about refunds or reversals" do
      order = create(:order, customer:, status: "paid", needs_refund: true, payment_reversed_at: Time.current)
      tickets = create_list(:ticket, 2, order:)

      get "/api/v1/orders/#{order.id}", headers: headers

      expect(data["tickets"]).to eq(tickets.map { |ticket| { "code" => ticket.code } })
      expect(data).not_to include("needs_refund", "payment_reversed_at")
    end

    it "shows the payment page only while the order is pending" do
      order = create(:order, customer:, payment_url: MidtransHelpers::PAYMENT_URL)

      { "pending" => MidtransHelpers::PAYMENT_URL, "paid" => nil, "expired" => nil, "cancelled" => nil }.each do |status, url|
        order.update!(status:)
        get "/api/v1/orders/#{order.id}", headers: headers

        expect(data).to include("status" => status, "payment_url" => url)
      end
    end

    it "gives 404 for someone else's order" do
      get "/api/v1/orders/#{create(:order).id}", headers: headers
      expect_error(:not_found, "not_found")
    end
  end

  describe "POST /api/v1/orders/:id/cancel" do
    def cancel(order) = post("/api/v1/orders/#{order.id}/cancel", headers: headers)

    it "cancels a pending order and gives its tickets back" do
      category.update!(available_count: 8)
      order = create(:order, customer:, ticket_category: category, quantity: 2)

      cancel(order)

      expect(response).to have_http_status(:ok)
      expect(data).to include("id" => order.id, "status" => "cancelled")
      expect(category.reload.available_count).to eq(10)
    end

    %w[paid expired cancelled].each do |status|
      it "gives 409 for a #{status} order" do
        order = create(:order, customer:, ticket_category: category, status:)

        cancel(order)

        expect_error(:conflict, "order_not_cancellable")
        expect(order.reload.status).to eq(status)
      end
    end

    it "gives 404 for someone else's order" do
      order = create(:order)
      cancel(order)

      expect_error(:not_found, "not_found")
      expect(order.reload).to be_pending
    end
  end

  it "keeps every order endpoint for logged-in customers" do
    order = create(:order)
    organizer = auth_headers(create(:user, :organizer))
    requests = [ [ :get, "/api/v1/orders" ], [ :get, "/api/v1/orders/#{order.id}" ],
      [ :post, "/api/v1/orders/#{order.id}/cancel" ] ]

    requests.each do |verb, path|
      public_send(verb, path)
      expect_error(:unauthorized, "unauthenticated")

      public_send(verb, path, headers: organizer)
      expect_error(:forbidden, "forbidden")
    end
  end
end
