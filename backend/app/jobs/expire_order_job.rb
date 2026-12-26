# Ends one hold when its payment grace period is over. ExpireStaleOrdersJob catches any order this job misses.
class ExpireOrderJob < ApplicationJob
  # Solid Queue shares the app database, so without this the job would be written inside the caller's transaction.
  self.enqueue_after_transaction_commit = true

  # Takes an id, not the order, so a deleted order is simply not found.
  def perform(order_id)
    order = Order.overdue.find_by(id: order_id)
    Orders::Release.call(order, to: "expired") if order
  end
end
