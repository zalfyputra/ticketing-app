class OrderSerializer
  def self.call(order)
    event = order.event
    category = order.ticket_category

    {
      id: order.id, status: order.status, quantity: order.quantity,
      unit_price_idr: order.unit_price_idr, total_idr: order.total_idr,
      expires_at: order.expires_at, paid_at: order.paid_at,
      payment_url: (order.payment_url if order.pending?),
      event: { id: event.id, title: event.title, starts_at: event.starts_at, venue: event.venue, city: event.city },
      ticket_category: { id: category.id, name: category.name },
      tickets: order.tickets.map { |ticket| { code: ticket.code } }
    }
  end
end
