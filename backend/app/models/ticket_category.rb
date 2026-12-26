class TicketCategory < ApplicationRecord
  belongs_to :event

  before_validation(on: :create) { self.available_count ||= quota }

  validates :name, presence: true, uniqueness: { scope: :event_id }
  validates :price_idr, :quota, numericality: { only_integer: true, greater_than: 0 }
end
