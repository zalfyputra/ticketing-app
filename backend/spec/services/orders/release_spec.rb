require "rails_helper"

RSpec.describe Orders::Release do
  let(:category) { create(:ticket_category, quota: 10, available_count: 0) }
  let(:order) { create(:order, ticket_category: category, quantity: 2) }

  %w[expired cancelled].each do |status|
    it "marks a pending order #{status} and gives its tickets back" do
      expect(described_class.call(order, to: status)).to be(true)
      expect(order.reload.status).to eq(status)
      expect(category.reload.available_count).to eq(2)
    end
  end

  it "does nothing the second time" do
    described_class.call(order, to: "expired")

    expect(described_class.call(order, to: "cancelled")).to be(false)
    expect(order.reload).to be_expired
    expect(category.reload.available_count).to eq(2)
  end

  it "does not touch an order that was paid after it was loaded" do
    Order.find(order.id).paid!

    expect(described_class.call(order, to: "expired")).to be(false)
    expect(order.reload).to be_paid
    expect(category.reload.available_count).to eq(0)
  end

  it "keeps the order pending when the tickets cannot be given back" do
    category.update!(available_count: 9)

    expect { described_class.call(order, to: "expired") }.to raise_error(ActiveRecord::StatementInvalid)
    expect(order.reload).to be_pending
    expect(category.reload.available_count).to eq(9)
  end

  it "accepts only expired and cancelled" do
    [ "paid", "pending", nil ].each do |status|
      expect { described_class.call(order, to: status) }.to raise_error(ArgumentError)
    end
    expect(order.reload).to be_pending
  end

  describe "under concurrent load" do
    # Threads use their own connections, so the data must really be committed.
    self.use_transactional_tests = false

    after { [ Ticket, Order, TicketCategory, Event, User ].each(&:delete_all) }

    it "gives the tickets back once when 5 threads release the same order" do
      results = race([ order.id ] * 5) { |id| described_class.call(Order.find(id), to: "expired") }

      expect(results.tally).to eq(true => 1, false => 4)
      expect(category.reload.available_count).to eq(2)
    end
  end
end
