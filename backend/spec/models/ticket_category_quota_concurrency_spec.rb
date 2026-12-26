require "rails_helper"

RSpec.describe TicketCategory, "quota and price changes under concurrent load" do
  # Threads use their own connections, so the data must really be committed.
  self.use_transactional_tests = false

  after { [ Ticket, Order, described_class, Event, User ].each(&:delete_all) }

  let!(:event) { create(:event) }
  let!(:category) { create(:ticket_category, event:, quota: 10) }

  def reserve(customer, quantity: 1)
    Orders::Reserve.call(
      customer: User.find(customer.id), event: Event.find(event.id),
      ticket_category_id: category.id, quantity:, idempotency_key: SecureRandom.uuid
    )
  end

  it "keeps the count equal to the tickets taken while buyers reserve and the quota changes" do
    # Loaded before the race, so every count they hold is out of date once a buyer gets in.
    changes = [ 40, 25, 30, 35 ].map { |quota| [ described_class.find(category.id), quota ] }
    buyers = create_list(:user, 20)

    results = race((buyers + changes).shuffle) do |item|
      if item.is_a?(User)
        reserve(item)
        :reserved
      else
        # A change that runs before the first sale would prove nothing.
        Timeout.timeout(10) { sleep 0.001 until Order.exists? }
        item.first.change_quota!(item.last)
        :changed
      end
    end

    expect(results.tally.except("sold_out")).to match(reserved: a_value_between(10, 20), changed: 4)
    taken = Order.holding_stock.sum(:quantity)
    expect(taken).to eq(results.count(:reserved))
    category.reload
    expect(category.quota - category.available_count).to eq(taken)
  end

  it "counts a sale that commits while the quota change waits" do
    stale = described_class.find(category.id)
    buyer = create(:user)

    while_blocked(-> { stale.change_quota!(15) }) { reserve(buyer, quantity: 4) }

    expect(category.reload).to have_attributes(quota: 15, available_count: 11)
  end

  it "refuses a quota that a sale makes too low while the change waits" do
    stale = described_class.find(category.id)
    buyer = create(:user)

    result = while_blocked(-> { stale.change_quota!(3) }) { reserve(buyer, quantity: 4) }

    expect(result).to eq("quota_below_committed")
    expect(category.reload).to have_attributes(quota: 10, available_count: 6)
  end

  it "charges the price that is current once the reservation has the category" do
    buyer = create(:user)

    result = while_blocked(-> { reserve(buyer, quantity: 2) }) do
      described_class.find(category.id).update!(price_idr: 400_000)
    end

    expect(result.order).to have_attributes(unit_price_idr: 400_000, total_idr: 800_000)
  end
end
