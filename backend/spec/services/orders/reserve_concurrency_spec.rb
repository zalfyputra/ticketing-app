require "rails_helper"

RSpec.describe Orders::Reserve, "under concurrent load" do
  # Threads use their own connections, so the data must really be committed.
  self.use_transactional_tests = false

  after { [ Order, TicketCategory, Event, User ].each(&:delete_all) }

  let!(:event) { create(:event) }
  let!(:category) { create(:ticket_category, event:, quota: 10) }

  # Runs the block once per item, each in its own thread and connection, all released together.
  # Returns "sold_out"-style codes for domain errors and the exception itself for anything else.
  def race(items)
    barrier = Concurrent::CyclicBarrier.new(items.size)
    threads = items.map do |item|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do |connection|
          connection.select_value("SELECT 1")
          raise "threads did not start together" unless barrier.wait(10)

          yield item
        end
      rescue ApiError => error
        error.code
      rescue StandardError => error
        error
      end
    end
    threads.map(&:value)
  end

  # Loads its own records, as separate requests would.
  def reserve(customer, quantity:, key: SecureRandom.uuid, ticket_category: category)
    described_class.call(
      customer: User.find(customer.id), event: Event.find(event.id),
      ticket_category_id: ticket_category.id, quantity:, idempotency_key: key
    )
  end

  it "sells exactly 10 tickets to 50 simultaneous buyers" do
    customers = create_list(:user, 50)

    results = race(customers) do |customer|
      reserve(customer, quantity: 1)
      :reserved
    end

    expect(results.tally).to eq(reserved: 10, "sold_out" => 40)
    expect(category.reload.available_count).to eq(0)
    expect(Order.sum(:quantity)).to eq(10)
  end

  it "creates one order for 10 identical simultaneous requests" do
    customer = create(:user)

    results = race([ customer ] * 10) do |buyer|
      result = reserve(buyer, quantity: 1, key: "same")
      [ result.order.id, result.replayed ]
    end

    order = Order.sole
    expect(results.tally).to eq([ order.id, false ] => 1, [ order.id, true ] => 9)
    expect(category.reload.available_count).to eq(9)
  end

  it "holds the limit across categories for one customer" do
    customer = create(:user)
    other_category = create(:ticket_category, event:, quota: 10)

    results = race([ category, other_category, category, other_category, category ]) do |ticket_category|
      reserve(customer, quantity: 2, ticket_category:)
      :reserved
    end

    expect(results.tally).to eq(reserved: 2, "purchase_limit_exceeded" => 3)
    expect(Order.sum(:quantity)).to eq(4)
    expect(category.reload.available_count + other_category.reload.available_count).to eq(16)
  end
end
