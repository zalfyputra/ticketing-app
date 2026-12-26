require "rails_helper"

RSpec.describe Midtrans::Notification do
  let(:order) { build(:order, total_idr: 7_000_000, payment_reference: "TIX-abc") }

  def notification(**overrides) = described_class.new(signed_notification(order, **overrides))

  it "accepts the documented signature over the raw strings" do
    signature = Digest::SHA512.hexdigest("TIX-abc2007000000.00test-server-key")

    expect(notification(signature_key: signature)).to be_authentic
  end

  %i[order_id status_code gross_amount signature_key].each do |key|
    [ nil, 200, [ "200" ], { "a" => "b" }, "", "other", "\xFF" ].each do |value|
      it "rejects #{key} #{value.inspect} under the original signature" do
        expect(described_class.new(signed_notification(order).merge(key => value))).not_to be_authentic
      end
    end
  end

  [ nil, "", " " ].each do |key|
    it "rejects every signature when the server key is #{key.inspect}" do
      original = ENV["MIDTRANS_SERVER_KEY"]
      ENV["MIDTRANS_SERVER_KEY"] = key

      expect(notification).not_to be_authentic
    ensure
      ENV["MIDTRANS_SERVER_KEY"] = original
    end
  end

  {
    [ "settlement", nil ] => :paid,
    [ "settlement", "accept" ] => :paid,
    [ "settlement", "challenge" ] => :ignored,
    [ "settlement", "deny" ] => :ignored,
    [ "capture", "accept" ] => :paid,
    [ "capture", "challenge" ] => :ignored,
    [ "capture", nil ] => :ignored,
    [ "expire", nil ] => :expired,
    [ "cancel", nil ] => :cancelled,
    [ "deny", nil ] => :denied,
    [ "pending", nil ] => :ignored,
    [ "refund", nil ] => :ignored,
    [ nil, nil ] => :ignored
  }.each do |(transaction_status, fraud_status), outcome|
    it "reads #{transaction_status.inspect} with fraud status #{fraud_status.inspect} as #{outcome}" do
      expect(notification(transaction_status:, fraud_status:).outcome).to eq(outcome)
    end
  end

  [ { transaction_status: "settlement" }, { transaction_status: "capture", fraud_status: "accept" } ].each do |status|
    it "reads #{status} as paid only with status code 200" do
      expect(notification(status_code: "200", **status)).to have_attributes(outcome: :paid, unconfirmed_payment?: false)
      expect(notification(status_code: "201", **status)).to have_attributes(outcome: :ignored, unconfirmed_payment?: true)
    end
  end

  %w[expire cancel deny pending].each do |transaction_status|
    it "does not call #{transaction_status} an unconfirmed payment" do
      expect(notification(status_code: "202", transaction_status:)).not_to be_unconfirmed_payment
    end
  end

  {
    "7000000.00" => 7_000_000, "7000000" => 7_000_000, "9007199254740993.00" => 9_007_199_254_740_993,
    "7000000.01" => nil, "7000000.001" => nil, "-1.00" => nil, "7_000" => nil, "7e6" => nil, "NaN" => nil,
    "7000000.00\n" => nil, "" => nil, "abc" => nil, nil => nil
  }.each do |gross_amount, amount|
    it "reads the amount #{gross_amount.inspect} as #{amount.inspect}" do
      expect(notification(gross_amount:).amount_idr).to eq(amount)
    end
  end
end
