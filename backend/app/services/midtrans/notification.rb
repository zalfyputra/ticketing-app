module Midtrans
  # Reads a payment notification. Trust nothing in it until authentic? is true.
  class Notification
    def initialize(params)
      @params = params
    end

    def authentic?
      server_key = ENV["MIDTRANS_SERVER_KEY"].presence
      signature = params[:signature_key]
      # The raw strings are signed, so the amount must not be parsed or reformatted first.
      signed = params.values_at(:order_id, :status_code, :gross_amount)
      return false unless server_key && [ signature, *signed ].all?(String)

      expected = Digest::SHA512.hexdigest([ *signed, server_key ].join)
      ActiveSupport::SecurityUtils.secure_compare(expected, signature)
    end

    def outcome
      return confirmed? ? :paid : :ignored if reports_payment?

      case params[:transaction_status]
      when "expire" then :expired
      when "cancel" then :cancelled
      when "deny" then :denied
      else :ignored
      end
    end

    def unconfirmed_payment? = reports_payment? && !confirmed?

    def order_reference = params[:order_id]

    # Nil when the amount is not a whole number of rupiah.
    def amount_idr
      return unless params[:gross_amount].to_s.match?(/\A\d+(\.\d+)?\z/)

      amount = BigDecimal(params[:gross_amount])
      amount.to_i if amount.frac.zero?
    end

    private

    attr_reader :params

    def reports_payment? = %w[settlement capture].include?(params[:transaction_status])

    # transaction_status is not signed but status_code is, so a pending body altered to settlement fails here.
    def confirmed? = params[:status_code] == "200" && fraud_check_passed?

    # Some payment methods settle without a fraud_status. A capture always needs one.
    def fraud_check_passed?
      params[:fraud_status] == "accept" || (params[:fraud_status].nil? && params[:transaction_status] == "settlement")
    end
  end
end
