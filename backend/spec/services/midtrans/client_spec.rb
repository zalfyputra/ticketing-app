require "rails_helper"

RSpec.describe Midtrans::Client do
  let(:order) { create(:order, quantity: 2, payment_reference: "TIX-abc") }

  def create_transaction = described_class.new.create_transaction(order)

  it "creates a Snap transaction and returns its payment page" do
    order.update!(created_at: Time.utc(2026, 1, 1, 20, 30))
    request = stub_midtrans.with(
      basic_auth: [ "test-server-key", "" ],
      headers: { "Content-Type" => "application/json", "Accept" => "application/json" },
      body: {
        transaction_details: { order_id: "TIX-abc", gross_amount: 500_000 },
        expiry: { start_time: "2026-01-02 03:30:00 +0700", unit: "minute", duration: 10 }
      }
    )

    expect(create_transaction).to eq(MidtransHelpers::PAYMENT_URL)
    expect(request).to have_been_requested.once
  end

  it "waits at most 5 seconds to connect and 10 seconds for an answer" do
    stub_midtrans
    allow(Net::HTTP).to receive(:start).and_call_original

    create_transaction

    expect(Net::HTTP).to have_received(:start)
      .with("app.sandbox.midtrans.com", 443, hash_including(use_ssl: true, open_timeout: 5, read_timeout: 10))
  end

  {
    "a 401" => { status: 401, body: { error_messages: [ "raw-detail" ] }.to_json },
    "a 500" => { status: 500, body: "raw-detail" },
    "a redirect" => { status: 302, headers: { "Location" => "https://example.com" } },
    "a non-JSON body" => { status: 201, body: "<html>raw-detail</html>" },
    "an empty body" => { status: 201, body: "" },
    "a JSON array" => { status: 201, body: "[]" },
    "a JSON null" => { status: 201, body: "null" },
    "a missing redirect_url" => { status: 201, body: { token: "abc" }.to_json },
    "a blank redirect_url" => { status: 201, body: { redirect_url: "" }.to_json },
    "a redirect_url that is not a string" => { status: 201, body: { redirect_url: { a: 1 } }.to_json }
  }.each do |name, response|
    it "raises Midtrans::Error for #{name}" do
      stub_request(:post, MidtransHelpers::SNAP_URL).to_return(response)

      expect { create_transaction }.to raise_error(Midtrans::Error)
    end
  end

  [
    Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNREFUSED, Errno::ECONNRESET, EOFError,
    OpenSSL::SSL::SSLError
  ].each do |failure|
    it "raises Midtrans::Error for #{failure}" do
      stub_request(:post, MidtransHelpers::SNAP_URL).to_raise(failure)

      expect { create_transaction }.to raise_error(Midtrans::Error)
    end
  end

  it "raises a clear Midtrans::Error without a request when the server key is missing" do
    request = stub_midtrans

    [ nil, "" ].each do |key|
      stub_const("ENV", ENV.to_h.merge("MIDTRANS_SERVER_KEY" => key))
      expect { create_transaction }.to raise_error(Midtrans::Error, /MIDTRANS_SERVER_KEY/)
    end
    expect(request).not_to have_been_requested
  end

  it "logs a failure with the order reference and without credentials or the raw response" do
    stub_request(:post, MidtransHelpers::SNAP_URL).to_return(status: 401, body: "raw-detail")

    log = capture_log { expect { create_transaction }.to raise_error(Midtrans::Error) }

    expect(log).to include("TIX-abc", "401")
    expect(log).not_to include("test-server-key")
    expect(log).not_to include(Base64.strict_encode64("test-server-key:"))
    expect(log).not_to include("raw-detail")
  end
end
