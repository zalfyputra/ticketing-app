require "rails_helper"

RSpec.describe Orders::ConfirmPayment do
  let(:category) { create(:ticket_category, quota: 10, available_count: 8) }
  let(:order) { create(:order, ticket_category: category, quantity: 2) }

  it "marks a pending order paid, issues its tickets, and emails them" do
    freeze_time

    expect { expect(described_class.call(order)).to eq(:paid) }
      .to have_enqueued_mail(TicketMailer, :e_ticket).with(order).once

    expect(order.reload).to have_attributes(status: "paid", paid_at: Time.current, needs_refund: false)
    expect(order.tickets.map(&:ticket_category)).to eq([ category, category ])
    expect(order.tickets.map(&:code)).to all(match(/\ATKT-[A-Z0-9]{12}\z/))
    expect(order.tickets.map(&:code).uniq.size).to eq(2)
    expect(category.reload.available_count).to eq(8)
  end

  it "does nothing the second time" do
    described_class.call(order)
    paid_at = order.reload.paid_at

    travel(1.minute) do
      expect { expect(described_class.call(Order.find(order.id))).to eq(:already_paid) }.not_to have_enqueued_mail
    end
    expect(order.reload.paid_at).to eq(paid_at)
    expect(order.tickets.count).to eq(2)
  end

  %w[expired cancelled].each do |status|
    it "asks for a refund when the order was #{status} after it was loaded" do
      Orders::Release.call(Order.find(order.id), to: status)

      log = capture_log do
        expect { expect(described_class.call(order)).to eq(:needs_refund) }.not_to have_enqueued_mail
      end

      expect(log).to include("Order #{order.id} was paid after it was #{status}")
      expect(order.reload).to have_attributes(status:, needs_refund: true, paid_at: nil)
      expect(Ticket.count).to eq(0)
      expect(category.reload.available_count).to eq(10)
    end
  end

  it "keeps the order pending when a ticket cannot be created, so a retry succeeds" do
    allow(SecureRandom).to receive(:alphanumeric).and_return("A" * 12)

    expect {
      expect { described_class.call(order) }.to raise_error(ActiveRecord::RecordNotUnique)
    }.not_to have_enqueued_mail
    expect(order.reload).to have_attributes(status: "pending", paid_at: nil)
    expect(Ticket.count).to eq(0)

    allow(SecureRandom).to receive(:alphanumeric).and_call_original
    expect(described_class.call(Order.find(order.id))).to eq(:paid)
  end

  it "enqueues the email only after the transaction" do
    outside = ActiveRecord::Base.connection.open_transactions
    during = nil
    allow(TicketMailer).to receive(:e_ticket).and_wrap_original do |original, *args|
      during = ActiveRecord::Base.connection.open_transactions
      original.call(*args)
    end

    described_class.call(order)

    expect(during).to eq(outside)
  end

  [ ActiveJob::EnqueueError, RuntimeError ].each do |error_class|
    it "keeps the tickets and logs the order when enqueueing raises #{error_class}" do
      allow(ActionMailer::MailDeliveryJob.queue_adapter).to receive(:enqueue).and_raise(error_class, "queue is down")

      log = capture_log { expect(described_class.call(order)).to eq(:paid) }

      expect(log).to include("Could not enqueue the e-ticket email of order #{order.id}")
      expect(order.reload).to be_paid
      expect(order.tickets.count).to eq(2)
    end
  end

  it "keeps ticket codes out of the log, even at debug level" do
    log = capture_log do
      described_class.call(order)
      ActionMailer::MailDeliveryJob.perform_now("TicketMailer", "e_ticket", "deliver_now", args: [ order ])
    end

    expect(ActionMailer::Base.deliveries.last.to_s).to include(order.tickets.first.code)
    expect(log).to include("Ticket Create", "ActionMailer::MailDeliveryJob")
    order.tickets.each { |ticket| expect(log).not_to include(ticket.code) }
  end

  describe "under concurrent load" do
    # Threads use their own connections, so the data must really be committed.
    self.use_transactional_tests = false

    after { [ Ticket, Order, TicketCategory, Event, User ].each(&:delete_all) }

    it "issues the tickets once when 5 threads settle the same order" do
      order

      results = nil
      expect {
        results = race([ order.id ] * 5) { |id| described_class.call(Order.find(id)) }
      }.to have_enqueued_mail(TicketMailer, :e_ticket).once

      expect(results.tally).to eq(paid: 1, already_paid: 4)
      expect(Ticket.where(order:).count).to eq(2)
      expect(category.reload.available_count).to eq(8)
    end

    it "either pays or releases an order that is settled and expired at once" do
      order

      results = race(%i[settle expire settle expire settle]) do |action|
        loaded = Order.find(order.id)
        action == :settle ? described_class.call(loaded) : Orders::Release.call(loaded, to: "expired")
      end

      outcome = [ order.reload.status, order.needs_refund, Ticket.count, category.reload.available_count ]
      if order.paid?
        expect(outcome).to eq([ "paid", false, 2, 8 ])
        expect(results.tally).to eq(paid: 1, already_paid: 2, false => 2)
      else
        expect(outcome).to eq([ "expired", true, 0, 10 ])
        expect(results.tally).to eq(needs_refund: 3, true => 1, false => 1)
      end
    end
  end
end
