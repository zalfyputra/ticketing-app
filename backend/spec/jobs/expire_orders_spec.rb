require "rails_helper"

RSpec.describe "Expiring orders" do
  let(:category) { create(:ticket_category, quota: 10, available_count: 5) }

  def create_order(**attributes)
    create(:order, ticket_category: category, quantity: 2, **attributes)
  end

  describe ExpireOrderJob do
    let(:order) { create_order(expires_at: 10.minutes.from_now) }

    it "leaves the order pending during the grace period after expires_at" do
      travel_to(order.expires_at + 119.seconds) { described_class.perform_now(order.id) }

      expect(order.reload).to be_pending
      expect(category.reload.available_count).to eq(5)
    end

    it "expires the order 2 minutes after expires_at, once" do
      travel_to(order.expires_at + 2.minutes, with_usec: true) { 2.times { described_class.perform_now(order.id) } }

      expect(order.reload).to be_expired
      expect(category.reload.available_count).to eq(7)
    end

    %w[paid cancelled].each do |status|
      it "leaves a #{status} order alone" do
        order.update!(status:)
        travel_to(order.expires_at + 3.minutes) { described_class.perform_now(order.id) }

        expect(order.reload.status).to eq(status)
        expect(category.reload.available_count).to eq(5)
      end
    end

    it "ignores an order that no longer exists" do
      order.destroy!

      expect { described_class.perform_now(order.id) }.not_to raise_error
    end
  end

  describe ExpireStaleOrdersJob do
    it "expires only pending orders past the grace period" do
      stale = create_order(expires_at: 121.seconds.ago)
      fresh = create_order(expires_at: 1.minute.ago)
      paid = create_order(expires_at: 121.seconds.ago, status: "paid")

      described_class.perform_now

      expect([ stale, fresh, paid ].map { it.reload.status }).to eq(%w[expired pending paid])
      expect(category.reload.available_count).to eq(7)
    end

    it "logs an order it cannot expire and carries on with the rest" do
      full_category = create(:ticket_category, quota: 10)
      broken = create(:order, ticket_category: full_category, expires_at: 4.minutes.ago)
      stale = create_order(expires_at: 3.minutes.ago)

      log = capture_log { described_class.perform_now }

      expect(broken.reload).to be_pending
      expect(stale.reload).to be_expired
      expect(log).to match(/Could not expire order #{broken.id}: .*CheckViolation/)
    end
  end
end
