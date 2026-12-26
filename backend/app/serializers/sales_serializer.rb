class SalesSerializer
  # Takes a category loaded through TicketCategory.with_sales.
  def self.call(category)
    {
      id: category.id, name: category.name, quota: category.quota,
      sold: category.sold, held: category.held, available: category.available_count,
      revenue_idr: category.revenue_idr.to_i
    }
  end
end
