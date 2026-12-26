# Runs every minute (config/recurring.yml) to expire orders that ExpireOrderJob missed.
class ExpireStaleOrdersJob < ApplicationJob
  def perform
    Order.overdue.find_each do |order|
      Orders::Release.call(order, to: "expired")
    rescue StandardError => error
      # One bad order must not keep the others from expiring. The next run tries it again.
      logger.error("Could not expire order #{order.id}: #{error.class}: #{error.message}")
    end
  end
end
