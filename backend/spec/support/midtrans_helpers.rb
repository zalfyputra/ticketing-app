# Replaces any real key in the developer's environment.
ENV["MIDTRANS_SERVER_KEY"] = "test-server-key"

module MidtransHelpers
  SNAP_URL = "https://app.sandbox.midtrans.com/snap/v1/transactions"
  PAYMENT_URL = "https://app.sandbox.midtrans.com/snap/v4/redirection/abc"

  def stub_midtrans
    stub_request(:post, SNAP_URL).to_return(status: 201, body: { token: "abc", redirect_url: PAYMENT_URL }.to_json)
  end

  # A settlement notification as Midtrans sends it. The signature covers the overrides too.
  def signed_notification(order, **overrides)
    params = {
      order_id: order.payment_reference, status_code: "200", gross_amount: "#{order.total_idr}.00",
      transaction_status: "settlement", fraud_status: "accept"
    }.merge(overrides)
    signed = params.values_at(:order_id, :status_code, :gross_amount).join + ENV["MIDTRANS_SERVER_KEY"].to_s
    { signature_key: Digest::SHA512.hexdigest(signed) }.merge(params)
  end
end

RSpec.configure do |config|
  config.include MidtransHelpers
end
