module Orders
  # Ends an unpaid order and gives its tickets back. True only for the call that made the change.
  class Release
    STATUSES = %w[expired cancelled].freeze

    def self.call(order, to:)
      raise ArgumentError, "cannot release an order to #{to.inspect}" unless STATUSES.include?(to)

      Order.transaction do
        # Check and change are one statement, so simultaneous calls can never give the tickets back twice.
        released = Order.where(id: order.id, status: "pending")
          .update_all(status: to, updated_at: Time.current) == 1
        return_stock(order) if released
        released
      end
    end

    def self.return_stock(order)
      TicketCategory.where(id: order.ticket_category_id)
        .update_all([ "available_count = available_count + ?", order.quantity ])
    end
    private_class_method :return_stock
  end
end
