require "rails_helper"

RSpec.describe Orders::Reserve do
  let(:customer) { create(:user) }
  let(:event) { create(:event) }
  let(:category) { create(:ticket_category, event:, quota: 10) }

  def reserve(**overrides)
    described_class.call(
      customer:, event:, ticket_category_id: category.id, quantity: 2, idempotency_key: "key", **overrides
    )
  end

  def raise_api_error(code, status: :unprocessable_content)
    raise_error(ApiError) { |error| expect(error).to have_attributes(code:, status:) }
  end

  it "holds the tickets in a pending order for 10 minutes" do
    freeze_time do
      result = reserve

      expect(result.replayed).to be(false)
      expect(result.order).to be_persisted.and have_attributes(
        customer:, event:, ticket_category: category, quantity: 2, status: "pending",
        unit_price_idr: category.price_idr, total_idr: 2 * category.price_idr,
        expires_at: 10.minutes.from_now, idempotency_key: "key", payment_reference: /\ATIX-\h{20}\z/
      )
      expect(category.reload.available_count).to eq(8)
    end
  end

  [ 0, -1, 2.5, "2", nil ].each do |quantity|
    it "rejects quantity #{quantity.inspect}" do
      expect { reserve(quantity:) }.to raise_api_error("invalid_quantity")
      expect(category.reload.available_count).to eq(10)
    end
  end

  describe "the purchase limit" do
    it "rejects more tickets than the limit" do
      expect { reserve(quantity: 5) }.to raise_api_error("purchase_limit_exceeded")
      expect(category.reload.available_count).to eq(10)
    end

    it "counts paid and pending orders" do
      create(:order, customer:, ticket_category: category, quantity: 2, status: "paid")
      create(:order, customer:, ticket_category: category, quantity: 1)

      expect { reserve(quantity: 2) }.to raise_api_error("purchase_limit_exceeded")
      expect(reserve(quantity: 1).order).to be_pending
    end

    it "ignores expired and cancelled orders, other customers, and other events" do
      create(:order, customer:, ticket_category: category, quantity: 4, status: "expired")
      create(:order, customer:, ticket_category: category, quantity: 4, status: "cancelled")
      create(:order, ticket_category: category, quantity: 4)
      create(:order, customer:, quantity: 4)

      expect(reserve(quantity: 4).order).to be_pending
    end
  end

  describe "what can be bought" do
    it "rejects an order before the sale starts" do
      event.update!(sale_starts_at: 1.minute.from_now)
      expect { reserve }.to raise_api_error("sale_not_started")
    end

    it "rejects an order from the moment the sale ends" do
      freeze_time do
        event.update!(sale_ends_at: Time.current)
        expect { reserve }.to raise_api_error("sale_ended")
      end
    end

    it "does not find draft events" do
      event.draft!
      expect { reserve }.to raise_error(ActiveRecord::RecordNotFound)
    end

    it "does not find a category of another event" do
      other = create(:ticket_category)

      expect { reserve(ticket_category_id: other.id) }.to raise_error(ActiveRecord::RecordNotFound)
      expect(other.reload.available_count).to eq(10)
    end
  end

  describe "stock" do
    it "rejects an order for more than is left" do
      category.update!(available_count: 1)

      expect { reserve(quantity: 2) }.to raise_api_error("sold_out", status: :conflict)
      expect(category.reload.available_count).to eq(1)
    end

    it "gives the stock back when the order cannot be saved" do
      create(:order, payment_reference: "TIX-taken")
      allow(SecureRandom).to receive(:hex).and_return("taken")

      expect { reserve }.to raise_error(ActiveRecord::RecordNotUnique)
      expect(category.reload.available_count).to eq(10)
    end
  end

  describe "scheduling the expiry" do
    it "enqueues ExpireOrderJob 2 minutes after expires_at" do
      order = nil

      expect { order = reserve.order }.to have_enqueued_job(ExpireOrderJob).once
      expect(ExpireOrderJob).to have_been_enqueued.with(order.id).at(order.expires_at + 2.minutes)
    end

    it "enqueues nothing for a replay" do
      reserve

      expect { reserve }.not_to have_enqueued_job
    end

    it "waits for the surrounding transaction to commit" do
      expect {
        Order.transaction do
          expect { reserve }.not_to have_enqueued_job
        end
      }.to have_enqueued_job(ExpireOrderJob).once
    end

    it "enqueues nothing when the reservation is rolled back" do
      expect {
        Order.transaction do
          reserve
          raise ActiveRecord::Rollback
        end
      }.not_to have_enqueued_job
      expect(Order.count).to eq(0)
    end

    # Solid Queue's error reaches the caller. Active Job rescues its own, and perform_later returns false.
    [ SolidQueue::Job::EnqueueError, ActiveJob::EnqueueError ].each do |error_class|
      it "keeps the order and logs when enqueuing fails with #{error_class}" do
        allow(ExpireOrderJob.queue_adapter).to receive(:enqueue_at).and_raise(error_class, "queue is down")

        result = nil
        log = capture_log { result = reserve }

        expect(result).to have_attributes(order: Order.sole, replayed: false)
        expect(result.order).to be_pending
        expect(category.reload.available_count).to eq(8)
        expect(log).to include("Could not schedule expiry of order #{result.order.id}: #{error_class}: queue is down")
      end
    end
  end

  describe "the idempotency key" do
    it "is required" do
      expect { reserve(idempotency_key: nil) }.to raise_api_error("idempotency_key_missing")
      expect { reserve(idempotency_key: " ") }.to raise_api_error("idempotency_key_missing")
    end

    it "has at most 255 characters" do
      expect { reserve(idempotency_key: "k" * 256) }.to raise_api_error("idempotency_key_invalid")
      expect(reserve(idempotency_key: "k" * 255).order).to be_pending
    end

    it "replays the same request without taking stock again" do
      original = reserve.order
      result = reserve

      expect(result).to have_attributes(order: original, replayed: true)
      expect(category.reload.available_count).to eq(8)
    end

    it "replays when the category id arrives as a string" do
      original = reserve(ticket_category_id: category.id.to_s).order

      expect(reserve(ticket_category_id: category.id.to_s)).to have_attributes(order: original, replayed: true)
    end

    it "replays a paid order after the sale has closed" do
      original = reserve.order
      original.paid!
      event.update!(sale_starts_at: 2.days.ago, sale_ends_at: 1.day.ago)

      expect(reserve).to have_attributes(order: original, replayed: true)
    end

    it "rejects a different quantity, category, or event" do
      reserve
      other = create(:ticket_category, event:)

      expect { reserve(quantity: 1) }.to raise_api_error("idempotency_key_mismatch")
      expect { reserve(ticket_category_id: other.id) }.to raise_api_error("idempotency_key_mismatch")
      expect { reserve(event: create(:event)) }.to raise_api_error("idempotency_key_mismatch")
    end

    it "is not shared between customers" do
      original = reserve.order

      expect(reserve(customer: create(:user)).order).not_to eq(original)
    end

    %w[expired cancelled].each do |status|
      it "makes a new order after the first is #{status}" do
        original = reserve.order
        original.update!(status:)
        result = reserve

        expect(result.replayed).to be(false)
        expect(result.order).not_to eq(original)
      end
    end
  end
end
