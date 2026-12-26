class Order < ApplicationRecord
  HOLD_DURATION = 10.minutes
  # Payment ends at expires_at, but the notice of a last-second payment arrives later. Keep the tickets until then.
  PAYMENT_GRACE = 2.minutes

  belongs_to :customer, class_name: "User"
  belongs_to :event
  belongs_to :ticket_category
  has_many :tickets, -> { order(:id) }

  enum :status, { pending: "pending", paid: "paid", expired: "expired", cancelled: "cancelled" }, validate: true

  # Orders that keep their stock and their idempotency key.
  scope :holding_stock, -> { where(status: %w[pending paid]) }

  # Unpaid orders whose hold has run out.
  scope :overdue, -> { pending.where(expires_at: ..PAYMENT_GRACE.ago) }

  # Notes that Midtrans may have taken a payment back. True only for the first call on a paid order.
  def record_payment_reversal
    now = Time.current
    Order.paid.where(id:, payment_reversed_at: nil).update_all(payment_reversed_at: now, updated_at: now) == 1
  end
end
