module Orders
  # Turns a payment into tickets, once. Only call it for a verified payment of the full amount.
  class ConfirmPayment
    def self.call(order)
      # The lock reloads the order, so the status is current even if an expiry has just committed.
      result = order.with_lock do
        case order.status
        when "paid" then :already_paid
        when "pending"
          order.update!(status: "paid", paid_at: Time.current)
          issue_tickets(order)
          :paid
        else
          order.update!(needs_refund: true)
          :needs_refund
        end
      end

      send_e_ticket(order) if result == :paid
      if result == :needs_refund
        Rails.logger.warn("Order #{order.id} was paid after it was #{order.status}. Refund it by hand.")
      end
      result
    end

    def self.issue_tickets(order)
      order.quantity.times do
        order.tickets.create!(
          ticket_category_id: order.ticket_category_id,
          code: "TKT-#{SecureRandom.alphanumeric(12).upcase}"
        )
      end
    end
    private_class_method :issue_tickets

    # The tickets are already committed, so a failure here is logged, not raised: the customer can still
    # see them in the order. deliver_later raises some failures and returns false for others.
    def self.send_e_ticket(order)
      TicketMailer.e_ticket(order).deliver_later || raise("job was not enqueued")
    rescue StandardError => error
      Rails.logger.error(
        "Could not enqueue the e-ticket email of order #{order.id}: #{error.class}: #{error.message}"
      )
    end
    private_class_method :send_e_ticket
  end
end
