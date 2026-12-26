class TicketMailer < ApplicationMailer
  def e_ticket(order)
    @order = order
    @event = order.event
    @starts_at = @event.starts_at.in_time_zone("Asia/Jakarta").strftime("%A, %-d %B %Y, %H:%M WIB")

    mail to: order.customer.email, subject: "Your e-tickets for #{@event.title.squish}"
  end
end
