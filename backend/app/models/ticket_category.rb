class TicketCategory < ApplicationRecord
  # Keeps the total of the largest possible order within its bigint column.
  MAX_PRICE_IDR = (2**63 - 1) / MAX_INTEGER

  belongs_to :event
  has_many :orders

  before_validation(on: :create) { self.available_count ||= quota }

  validates :name, presence: true, uniqueness: { scope: :event_id }, length: { maximum: 255 }
  validates :price_idr, numericality: { only_integer: true, in: 1..MAX_PRICE_IDR }
  validates :quota, numericality: { only_integer: true, in: 1..MAX_INTEGER }

  # Adds sold, held and revenue_idr. One statement, so they always agree with available_count.
  scope :with_sales, -> {
    left_joins(:orders).group(:id).select(
      "ticket_categories.*",
      "COALESCE(SUM(orders.quantity) FILTER (WHERE orders.status = 'paid'), 0) AS sold",
      "COALESCE(SUM(orders.quantity) FILTER (WHERE orders.status = 'pending'), 0) AS held",
      "COALESCE(SUM(orders.total_idr) FILTER (WHERE orders.status = 'paid'), 0) AS revenue_idr"
    )
  }

  # Moves available_count by the same amount, so held and sold tickets stay counted.
  def change_quota!(new_quota)
    # The lock reloads the row, so a sale that committed while this waited is counted.
    with_lock do
      committed = quota - available_count
      self.quota = new_quota
      validate!
      if quota < committed
        raise ApiError.new("quota_below_committed", status: :unprocessable_content,
          message: "Quota cannot go below the #{committed} tickets already held or sold.")
      end

      update!(available_count: quota - committed)
    end
  end
end
