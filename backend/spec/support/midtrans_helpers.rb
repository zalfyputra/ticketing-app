# Replaces any real key in the developer's environment.
ENV["MIDTRANS_SERVER_KEY"] = "test-server-key"

module MidtransHelpers
  SNAP_URL = "https://app.sandbox.midtrans.com/snap/v1/transactions"
  PAYMENT_URL = "https://app.sandbox.midtrans.com/snap/v4/redirection/abc"

  def stub_midtrans
    stub_request(:post, SNAP_URL).to_return(status: 201, body: { token: "abc", redirect_url: PAYMENT_URL }.to_json)
  end
end

RSpec.configure do |config|
  config.include MidtransHelpers
end
