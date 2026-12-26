class Event < ApplicationRecord
  TYPES = %w[concert sports festival theater conference].freeze

  belongs_to :organizer, class_name: "User"
  has_many :ticket_categories

  enum :event_type, TYPES.index_by(&:itself), validate: true
  enum :status, { draft: "draft", published: "published" }, validate: true

  validates :title, :venue, :city, :starts_at, :sale_starts_at, :sale_ends_at, presence: true
  validates :sale_ends_at, comparison: { greater_than: :sale_starts_at }, if: -> { sale_starts_at && sale_ends_at }
  validates :starts_at, comparison: { greater_than_or_equal_to: :sale_ends_at }, if: -> { sale_ends_at && starts_at }
  validates :max_tickets_per_customer, numericality: { only_integer: true, greater_than_or_equal_to: 1 }
end
