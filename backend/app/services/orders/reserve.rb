module Orders
  # Holds tickets for a customer in a new pending order, or returns the order an earlier identical request made.
  class Reserve
    MAX_KEY_LENGTH = 255

    Result = Data.define(:order, :replayed)

    def self.call(...) = new(...).call

    def initialize(customer:, event:, ticket_category_id:, quantity:, idempotency_key:)
      @customer = customer
      @event = event
      @ticket_category_id = ticket_category_id
      @quantity = quantity
      @idempotency_key = idempotency_key
    end

    # The order of these steps matters. The lock makes one customer's requests take turns, so the key
    # and limit checks see every earlier order. The key comes before validation, so a retry still gets
    # its order after the sale closes.
    def call
      validate_key!

      result = Order.transaction do
        customer.lock!
        existing = Order.holding_stock.find_by(customer:, idempotency_key:)
        next replay(existing) if existing

        validate_quantity!
        validate_sale_window!
        category = event.ticket_categories.find(ticket_category_id)
        check_purchase_limit!
        take_stock!(category)
        category.reload # The price may have changed while take_stock! waited for the row.
        Result.new(order: create_order!(category), replayed: false)
      end
      schedule_expiry(result.order) unless result.replayed
      result
    end

    private

    attr_reader :customer, :event, :ticket_category_id, :quantity, :idempotency_key

    def validate_key!
      reject!("idempotency_key_missing", "Idempotency key is required.") if idempotency_key.blank?
      return if idempotency_key.length <= MAX_KEY_LENGTH

      reject!("idempotency_key_invalid", "Idempotency key must be at most #{MAX_KEY_LENGTH} characters.")
    end

    def replay(order)
      # Compared as strings because the id may come from JSON as a number or a string.
      same_request = order.event_id == event.id &&
        order.ticket_category_id.to_s == ticket_category_id.to_s &&
        order.quantity == quantity
      return Result.new(order:, replayed: true) if same_request

      reject!("idempotency_key_mismatch", "This idempotency key was already used for a different order.")
    end

    def validate_quantity!
      return if quantity.is_a?(Integer) && quantity.positive?

      reject!("invalid_quantity", "Quantity must be a whole number of at least 1.")
    end

    def validate_sale_window!
      raise ActiveRecord::RecordNotFound, "Event is not published" unless event.published?

      now = Time.current
      reject!("sale_not_started", "Ticket sales have not started yet.") if now < event.sale_starts_at
      reject!("sale_ended", "Ticket sales have ended.") if now >= event.sale_ends_at
    end

    def check_purchase_limit!
      limit = event.max_tickets_per_customer
      held = Order.holding_stock.where(customer:, event:).sum(:quantity)
      return if held + quantity <= limit

      reject!("purchase_limit_exceeded", "You can buy at most #{limit} tickets for this event.")
    end

    # Check and decrement are one statement, so two buyers can never both take the last ticket.
    def take_stock!(category)
      taken = TicketCategory.where(id: category.id).where("available_count >= ?", quantity)
        .update_all([ "available_count = available_count - ?", quantity ])
      return if taken == 1

      reject!("sold_out", "Not enough tickets left in this category.", status: :conflict)
    end

    # The reference is set here, not after Midtrans responds, so an early webhook can find its order.
    def create_order!(category)
      Order.create!(
        customer:, event:, ticket_category: category, quantity:, idempotency_key:,
        unit_price_idr: category.price_idr,
        total_idr: category.price_idr * quantity,
        expires_at: Order::HOLD_DURATION.from_now,
        payment_reference: "TIX-#{SecureRandom.hex(10)}"
      )
    end

    # The order is already committed, so a failure here is logged, not raised: the customer keeps the order
    # and ExpireStaleOrdersJob expires it. perform_later raises some failures and only records others on the job.
    def schedule_expiry(order)
      ExpireOrderJob.set(wait_until: order.expires_at + Order::PAYMENT_GRACE).perform_later(order.id) do |job|
        raise job.enqueue_error || "job was not enqueued" unless job.successfully_enqueued?
      end
    rescue StandardError => error
      Rails.logger.error("Could not schedule expiry of order #{order.id}: #{error.class}: #{error.message}")
    end

    def reject!(code, message, status: :unprocessable_content)
      raise ApiError.new(code, status:, message:)
    end
  end
end
