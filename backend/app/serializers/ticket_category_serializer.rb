class TicketCategorySerializer
  def self.call(category)
    { id: category.id, name: category.name, price_idr: category.price_idr, available_count: category.available_count }
  end
end
