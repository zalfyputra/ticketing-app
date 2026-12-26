require "net/http"

module Midtrans
  # Opens hosted payment pages through the Snap API.
  class Client
    SNAP_URI = URI("https://app.sandbox.midtrans.com/snap/v1/transactions").freeze

    def create_transaction(order)
      server_key = ENV["MIDTRANS_SERVER_KEY"].presence || raise(Error, "MIDTRANS_SERVER_KEY is not set")

      response = post(payload(order), server_key)
      raise Error, "HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

      redirect_url = JSON.parse(response.body)["redirect_url"]
      raise Error, "no redirect_url in the response" unless redirect_url.is_a?(String) && redirect_url.present?

      redirect_url
    rescue StandardError => error
      # Everything becomes Midtrans::Error, because that is what makes the caller give the tickets back.
      # Other messages can quote the raw response, so only their class is kept.
      reason = error.is_a?(Error) ? error.message : error.class.name
      Rails.logger.error("Midtrans transaction for order #{order.payment_reference} failed: #{reason}")
      raise Error, reason
    end

    private

    def post(body, server_key)
      request = Net::HTTP::Post.new(SNAP_URI, "Content-Type" => "application/json", "Accept" => "application/json")
      request.basic_auth(server_key, "")
      request.body = body.to_json

      Net::HTTP.start(SNAP_URI.host, SNAP_URI.port, use_ssl: true, open_timeout: 5, read_timeout: 10) do |http|
        http.request(request)
      end
    end

    def payload(order)
      {
        transaction_details: { order_id: order.payment_reference, gross_amount: order.total_idr },
        expiry: {
          start_time: order.created_at.strftime("%Y-%m-%d %H:%M:%S %z"),
          unit: "minute",
          duration: Order::HOLD_DURATION.in_minutes.to_i
        }
      }
    end
  end
end
