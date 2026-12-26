class EventSerializer
  def self.call(event)
    {
      id: event.id, title: event.title, event_type: event.event_type, performer: event.performer,
      venue: event.venue, city: event.city, starts_at: event.starts_at,
      sale_starts_at: event.sale_starts_at, sale_ends_at: event.sale_ends_at,
      status: event.status, max_tickets_per_customer: event.max_tickets_per_customer
    }
  end
end
