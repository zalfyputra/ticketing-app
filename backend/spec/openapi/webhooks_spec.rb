require "swagger_helper"

RSpec.describe "Webhooks", type: :request do
  path "/api/v1/webhooks/midtrans" do
    post "Receive a payment notification from Midtrans" do
      tags "Webhooks"
      description <<~MARKDOWN
        **Midtrans calls this, not API users.** It needs no token, because `signature_key` proves the sender.
        The example below has no valid signature, so trying it out answers 401.

        A payment turns a pending order into tickets. A cancelled or expired payment gives the held tickets back.
        Repeated notifications change nothing.
      MARKDOWN
      consumes "application/json"
      produces "application/json"
      parameter name: :body, in: :body, required: true, schema: {
        type: :object, required: %i[order_id status_code gross_amount signature_key transaction_status],
        description: "The fields this API reads. Midtrans sends more.",
        properties: {
          order_id: { type: :string, example: "TIX-example", description: "Payment reference of the order, not its `id`." },
          status_code: { type: :string, example: "200", description: "A payment counts only with `200`." },
          gross_amount: { type: :string, example: "1500000.00", description: "Rupiah, as text. Must equal the order total." },
          signature_key: { type: :string, example: "sha512-hex-digest",
            description: "SHA-512 of `order_id`, `status_code`, `gross_amount` and the server key, joined." },
          transaction_status: { type: :string, example: "settlement",
            description: "`settlement`, or `capture` with fraud status `accept`, is a payment. `expire` and `cancel` release " \
              "the tickets. `deny` on a paid order is recorded for review. Others are ignored." },
          fraud_status: { type: :string, nullable: true, example: "accept",
            description: "A payment counts only with `accept`. A `settlement` may leave it out." }
        }
      }
      let(:order) { create(:order) }
      let(:body) { signed_notification(order) }

      response "200", "Accepted, with an empty body. Unknown orders are accepted too" do
        run_test! { expect(order.reload).to be_paid }
      end

      error_response "401", "The signature is missing or wrong",
        code: "invalid_signature", message: "Missing or invalid signature" do
        before { body[:signature_key] = "sha512-hex-digest" }
      end

      error_response "422", "The amount is not the order total",
        code: "amount_mismatch", message: "The amount does not match the order" do
        let(:body) { signed_notification(order, gross_amount: "1.00") }
      end

      error_response "503", "The database failed. Midtrans sends the notification again",
        code: "temporarily_unavailable", message: "Temporarily unavailable, try again later" do
        before { allow(Order).to receive(:find_by).and_raise(ActiveRecord::ConnectionNotEstablished) }
      end
    end
  end
end
