require "rails_helper"

RSpec.describe "Midtrans webhook", type: :request do
  let(:category) { create(:ticket_category, quota: 10, available_count: 8) }
  let(:order) { create(:order, ticket_category: category, quantity: 2) }

  def notify(params) = post("/api/v1/webhooks/midtrans", params:, as: :json)

  def notify_signed(**overrides) = notify(signed_notification(order, **overrides))

  def stock = category.reload.available_count

  def expect_error(status, code)
    expect(response).to have_http_status(status)
    expect(response.parsed_body["error"]).to match("code" => code, "message" => String, "details" => Hash)
  end

  def expect_no_change
    expect { yield }.not_to change { [ order.reload.attributes, Ticket.count, stock ] }
  end

  { "settlement" => {}, "settlement without a fraud status" => { fraud_status: nil },
    "accepted capture" => { transaction_status: "capture" } }.each do |name, overrides|
    it "issues tickets for a #{name}" do
      expect { notify_signed(**overrides) }.to have_enqueued_mail(TicketMailer, :e_ticket).once

      expect(response).to have_http_status(:ok)
      expect(order.reload).to be_paid
      expect(order.paid_at).to be_present
      expect(order.tickets.map(&:code).uniq.size).to eq(2)
      expect(stock).to eq(8)
    end
  end

  [ "challenge", "deny", nil ].each do |fraud_status|
    it "issues no tickets for a capture with fraud status #{fraud_status.inspect}, and logs the order" do
      log = capture_log do
        expect { expect_no_change { notify_signed(transaction_status: "capture", fraud_status:) } }.not_to have_enqueued_mail
      end

      expect(response).to have_http_status(:ok)
      expect(order.reload).to be_pending
      expect(log).to match(/Order #{order.id}: Midtrans reported a payment .* fraud status other than accept/)
    end
  end

  { "settlement" => {}, "accepted capture" => { transaction_status: "capture" } }.each do |name, overrides|
    it "issues no tickets for a #{name} whose signed status code is 201, and logs the order" do
      log = capture_log do
        expect { expect_no_change { notify_signed(status_code: "201", **overrides) } }.not_to have_enqueued_mail
      end

      expect(response).to have_http_status(:ok)
      expect(order.reload).to be_pending
      expect(log).to match(/Order #{order.id}: Midtrans reported a payment without status code 200/)
    end
  end

  %w[challenge deny].each do |fraud_status|
    it "issues no tickets for a settlement with fraud status #{fraud_status}, and logs the order" do
      log = capture_log do
        expect { expect_no_change { notify_signed(fraud_status:) } }.not_to have_enqueued_mail
      end

      expect(response).to have_http_status(:ok)
      expect(log).to match(/Order #{order.id}: Midtrans reported a payment .* fraud status other than accept/)
    end
  end

  it "issues tickets once for a repeated settlement" do
    expect { 2.times { notify_signed } }.to have_enqueued_mail(TicketMailer, :e_ticket).once

    expect(response).to have_http_status(:ok)
    expect(order.tickets.count).to eq(2)
  end

  it "accepts a settlement after expires_at while the order is still pending" do
    order.update!(expires_at: 1.minute.ago)
    notify_signed

    expect(order.reload).to be_paid
  end

  it "accepts a settlement after a deny" do
    expect_no_change { notify_signed(transaction_status: "deny", status_code: "202") }
    expect(response).to have_http_status(:ok)

    notify_signed
    expect(order.reload).to be_paid
    expect(order.payment_reversed_at).to be_nil
  end

  it "records a possible reversal once for a deny on a paid order" do
    freeze_time
    notify_signed
    reversed_at = Time.current

    log = capture_log { notify_signed(transaction_status: "deny", status_code: "202") }

    expect(response).to have_http_status(:ok)
    expect(log).to match(/Order #{order.id}.*may be a reversal/)
    expect(order.reload).to have_attributes(status: "paid", payment_reversed_at: reversed_at, needs_refund: false)
    expect(order.tickets.count).to eq(2)
    expect(stock).to eq(8)

    travel 1.minute
    expect_no_change { notify_signed(transaction_status: "deny", status_code: "202") }
    expect(response).to have_http_status(:ok)
  end

  %w[expired cancelled].each do |status|
    it "ignores a deny on an order that is #{status}" do
      order.update!(status:)

      expect_no_change { notify_signed(transaction_status: "deny") }
      expect(response).to have_http_status(:ok)
    end

    it "marks a settlement on an order that is #{status} for a refund" do
      order.update!(status:)

      log = capture_log { expect { notify_signed }.not_to have_enqueued_mail }

      expect(response).to have_http_status(:ok)
      expect(log).to include("Order #{order.id} was paid after it was #{status}")
      expect(order.reload).to have_attributes(status:, needs_refund: true)
      expect(Ticket.count).to eq(0)
      expect(stock).to eq(8)
    end
  end

  { "expire" => "expired", "cancel" => "cancelled" }.each do |transaction_status, status|
    it "gives the tickets back for #{transaction_status} on a pending order" do
      2.times { notify_signed(transaction_status:, status_code: "202") }

      expect(response).to have_http_status(:ok)
      expect(order.reload.status).to eq(status)
      expect(stock).to eq(10)
    end

    it "ignores #{transaction_status} on a paid order" do
      notify_signed

      expect_no_change { notify_signed(transaction_status:) }
      expect(response).to have_http_status(:ok)
      expect(order.reload).to be_paid
    end
  end

  describe "signature" do
    { "wrong" => "0" * 128, "short" => "abc", "empty" => "", "missing" => nil }.each do |name, signature_key|
      it "rejects a #{name} signature" do
        expect_no_change { notify_signed(signature_key:) }
        expect_error(:unauthorized, "invalid_signature")
      end
    end

    it "is checked before the order is looked up" do
      notify(signed_notification(order, order_id: "unknown", signature_key: "wrong"))
      expect_error(:unauthorized, "invalid_signature")
    end

    it "rejects everything when the server key is missing" do
      original = ENV.delete("MIDTRANS_SERVER_KEY")

      expect_no_change { notify_signed }
      expect_error(:unauthorized, "invalid_signature")
    ensure
      ENV["MIDTRANS_SERVER_KEY"] = original
    end

    it "rejects an empty body and a JSON array" do
      [ {}, [ 1 ] ].each do |body|
        notify(body)
        expect_error(:unauthorized, "invalid_signature")
      end
    end

    %i[order_id status_code gross_amount signature_key transaction_status fraud_status].each do |key|
      [ 1, [ "x" ], { a: "b" }, true, "a\0b" ].each do |value|
        it "answers 422 for #{key} #{value.inspect}" do
          expect_no_change { notify(signed_notification(order).merge(key => value)) }
          expect_error(:unprocessable_content, "validation_failed")
        end
      end
    end

    it "answers 400 for a body that is not JSON" do
      post "/api/v1/webhooks/midtrans", params: "{", headers: { "Content-Type" => "application/json" }
      expect_error(:bad_request, "bad_request")
    end
  end

  %w[499999.00 500000.50 1.00 abc].each do |gross_amount|
    it "rejects the validly signed amount #{gross_amount}" do
      log = capture_log { expect_no_change { notify_signed(gross_amount:) } }

      expect_error(:unprocessable_content, "amount_mismatch")
      expect(log).to include("Order #{order.id}: Midtrans sent an amount that does not match")
    end
  end

  it "logs and accepts an unknown reference" do
    log = capture_log { notify_signed(order_id: "payment_notif_test_1") }

    expect(response).to have_http_status(:ok)
    expect(log).to include('Midtrans notification for an unknown order: "payment_notif_test_1"')
  end

  describe "database errors" do
    {
      "a lost connection" => -> { raise ActiveRecord::ConnectionFailed, "secret-detail" },
      "an exhausted pool" => -> { raise ActiveRecord::ConnectionTimeoutError, "secret-detail" },
      "an invalid record" => -> { raise ActiveRecord::RecordInvalid.new(Ticket.new.tap { |t| t.errors.add(:base, "secret-detail") }) },
      "a missing record" => -> { raise ActiveRecord::RecordNotFound, "secret-detail" },
      "a ticket code collision" => -> { "A" * 12 }
    }.each do |name, code_source|
      it "answers 503 for #{name}, so a repeat of the notification pays the order" do
        allow(SecureRandom).to receive(:alphanumeric) { code_source.call }

        log = capture_log do
          expect { expect_no_change { notify_signed } }.not_to have_enqueued_mail
        end

        expect_error(:service_unavailable, "temporarily_unavailable")
        expect(order.reload).to be_pending
        expect(log).to match(/Midtrans notification for order #{order.id} failed: ActiveRecord::\w+$/)
        expect(log + response.body).not_to match(/secret-detail|TKT-|duplicate key/)

        allow(SecureRandom).to receive(:alphanumeric).and_call_original
        notify_signed
        expect(response).to have_http_status(:ok)
        expect(order.reload).to be_paid
        expect(order.tickets.count).to eq(2)
      end
    end

    it "answers 503 when the order cannot be looked up" do
      params = signed_notification(order)
      allow(Order).to receive(:find_by).and_raise(ActiveRecord::ConnectionNotEstablished, "secret-detail")

      log = capture_log { notify(params) }

      expect_error(:service_unavailable, "temporarily_unavailable")
      expect(log).to include("Midtrans notification for an unidentified order failed: ActiveRecord::ConnectionNotEstablished")
      expect(log).not_to include("secret-detail")
    end

    it "does not hide other errors" do
      allow(SecureRandom).to receive(:alphanumeric).and_raise(NoMethodError, "a bug")

      expect { notify_signed }.to raise_error(NoMethodError, "a bug")
      expect(order.reload).to be_pending
    end
  end

  it "keeps the signature, the server key, and ticket codes out of the log" do
    log = capture_log { notify_signed }

    expect(log).to include("transaction_status")
    expect(log).not_to include(signed_notification(order)[:signature_key])
    expect(log).not_to include(ENV.fetch("MIDTRANS_SERVER_KEY"))
    order.tickets.each { |ticket| expect(log).not_to include(ticket.code) }
  end
end
