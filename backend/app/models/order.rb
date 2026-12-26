class Order < ApplicationRecord
  HOLD_DURATION = 10.minutes

  belongs_to :customer, class_name: "User"
  belongs_to :event
  belongs_to :ticket_category

  enum :status, { pending: "pending", paid: "paid", expired: "expired", cancelled: "cancelled" }, validate: true

  # Orders that keep their stock and their idempotency key.
  scope :holding_stock, -> { where(status: %w[pending paid]) }

  # Unpaid orders whose hold has run out.
  scope :overdue, -> { pending.where(expires_at: ..Time.current) }
end
