class Api::V1::Webhooks::MidtransController < ApplicationController
  # The signature is the authentication.
  allow_unauthenticated_access

  def create
    notification = Midtrans::Notification.new(notification_params)
    unless notification.authentic?
      raise ApiError.new("invalid_signature", status: 401, message: "Missing or invalid signature")
    end

    order = Order.find_by(payment_reference: notification.order_reference)
    if order
      check_amount!(order, notification)
      if notification.unconfirmed_payment?
        logger.warn("Order #{order.id}: Midtrans reported a payment without status code 200, or with a fraud " \
          "status other than accept, so it was ignored. Check the payment in the Midtrans dashboard.")
      end
      apply(notification.outcome, order)
    else
      # Midtrans dashboard tests send these.
      logger.warn("Midtrans notification for an unknown order: #{notification.order_reference.inspect}")
    end

    head :ok
  rescue ActiveRecord::ActiveRecordError => error
    # 503, not 500: Midtrans repeats a notification four times after a 503 but only once after a 500.
    # Not a rescue_from, because Rails logs the message of what that handles, and it can contain a ticket code.
    logger.error("Midtrans notification for #{order ? "order #{order.id}" : "an unidentified order"} failed: #{error.class}")
    render_error("temporarily_unavailable", status: 503, message: "Temporarily unavailable, try again later")
  end

  private
    def notification_params
      string_params(:order_id, :status_code, :gross_amount, :signature_key, :transaction_status, :fraud_status)
    end

    def check_amount!(order, notification)
      return if notification.amount_idr == order.total_idr

      logger.warn("Order #{order.id}: Midtrans sent an amount that does not match the order total")
      raise ApiError.new("amount_mismatch", status: 422, message: "The amount does not match the order")
    end

    def apply(outcome, order)
      case outcome
      when :paid then Orders::ConfirmPayment.call(order)
      when :expired, :cancelled then Orders::Release.call(order, to: outcome.to_s)
      when :denied then record_possible_reversal(order)
      end
    end

    def record_possible_reversal(order)
      return unless order.record_payment_reversal

      logger.warn("Order #{order.id}: Midtrans sent a deny for a paid order. It may be a reversal, or a late " \
        "notice about an earlier failed attempt. Check the payment in the Midtrans dashboard.")
    end
end
