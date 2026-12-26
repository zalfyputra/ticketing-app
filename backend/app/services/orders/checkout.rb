module Orders
  # Reserves tickets and opens a payment page for them. Call it outside any transaction:
  # a wrapping one would stay open during the Midtrans request and delay Reserve's expiry job.
  class Checkout
    def self.call(**reservation)
      result = Reserve.call(**reservation)
      return result if result.replayed

      order = result.order
      begin
        payment_url = Midtrans::Client.new.create_transaction(order)
      rescue Midtrans::Error
        Release.call(order, to: "cancelled")
        raise ApiError.new("payment_provider_error", status: :bad_gateway,
          message: "The payment provider is unavailable, try again later.")
      end

      # Writes only the URL, then reloads: the order may have expired or been cancelled during the request.
      order.update!(payment_url:)
      order.reload
      result
    end
  end
end
