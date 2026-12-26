require "rails_helper"

RSpec.describe Event do
  it "builds valid events from every factory trait" do
    expect([ build(:event), build(:event, :draft), build(:event, :not_started), build(:event, :ended) ]).to all(be_valid)
  end

  it "defaults to a draft with a limit of 4 tickets per customer" do
    expect(described_class.new).to have_attributes(status: "draft", max_tickets_per_customer: 4)
  end

  it "lists only published events in the published scope" do
    published = create(:event)
    create(:event, :draft)

    expect(described_class.published).to contain_exactly(published)
  end

  it "accepts only known types and statuses" do
    expect(described_class::TYPES).to eq(%w[concert sports festival theater conference])
    expect(build(:event, event_type: "webinar")).not_to be_valid
    expect(build(:event, status: "archived")).not_to be_valid
  end

  it "requires every field except the performer" do
    event = described_class.new(max_tickets_per_customer: nil)
    event.validate

    expect(event.errors.attribute_names).to contain_exactly(
      :organizer, :title, :event_type, :venue, :city, :starts_at, :sale_starts_at, :sale_ends_at, :max_tickets_per_customer
    )
  end

  it "requires the sale to end after it starts" do
    now = Time.current
    expect(build(:event, sale_starts_at: now, sale_ends_at: now)).not_to be_valid
    expect(build(:event, sale_starts_at: now, sale_ends_at: now + 1.second)).to be_valid
  end

  it "requires the sale to end no later than the event starts" do
    starts_at = 3.days.from_now
    expect(build(:event, starts_at:, sale_ends_at: starts_at + 1.second)).not_to be_valid
    expect(build(:event, starts_at:, sale_ends_at: starts_at)).to be_valid
  end

  it "requires a whole ticket limit of at least 1" do
    expect(build(:event, max_tickets_per_customer: 0)).not_to be_valid
    expect(build(:event, max_tickets_per_customer: 1.5)).not_to be_valid
    expect(build(:event, max_tickets_per_customer: 1)).to be_valid
  end

  it "requires a ticket limit the column can hold" do
    expect(build(:event, max_tickets_per_customer: 2_147_483_647)).to be_valid
    expect(build(:event, max_tickets_per_customer: 2_147_483_648)).not_to be_valid
  end

  it "limits its text to 255 characters" do
    %i[title performer venue city].each do |field|
      expect(build(:event, field => "a" * 255)).to be_valid
      expect(build(:event, field => "a" * 256)).not_to be_valid
    end
  end

  describe "#publish!" do
    it "refuses an event without categories" do
      event = create(:event, :draft)

      expect { event.publish! }.to raise_error(ApiError) { |error| expect(error.code).to eq("event_has_no_categories") }
      expect(event.reload).to be_draft
    end

    it "publishes an event with a category" do
      event = create(:ticket_category, event: create(:event, :draft)).event
      event.publish!

      expect(event.reload).to be_published
    end
  end
end
