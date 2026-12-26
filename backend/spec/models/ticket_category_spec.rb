require "rails_helper"

RSpec.describe TicketCategory do
  it "starts with the whole quota available" do
    category = described_class.create!(event: create(:event), name: "VIP", price_idr: 1_000_000, quota: 25)

    expect(category.available_count).to eq(25)
  end

  it "keeps the available count when the quota is saved again" do
    category = create(:ticket_category, quota: 10, available_count: 3)
    category.update!(quota: 12)

    expect(category.reload.available_count).to eq(3)
  end

  it "requires a name that is unique within its event" do
    category = create(:ticket_category, name: "VIP")

    expect(build(:ticket_category, name: "")).not_to be_valid
    expect(build(:ticket_category, event: category.event, name: "VIP")).not_to be_valid
    expect(build(:ticket_category, name: "VIP")).to be_valid
  end

  it "requires a positive whole price and quota" do
    [ 0, -1, 1.5, nil ].each do |value|
      expect(build(:ticket_category, price_idr: value)).not_to be_valid
      expect(build(:ticket_category, quota: value)).not_to be_valid
    end
  end

  it "accepts the largest quota and price an order can be stored with, and nothing above" do
    max_quota = 2**31 - 1
    max_price = (2**63 - 1) / max_quota

    expect(build(:ticket_category, quota: max_quota, price_idr: max_price)).to be_valid
    expect(build(:ticket_category, quota: max_quota + 1)).not_to be_valid
    expect(build(:ticket_category, price_idr: max_price + 1)).not_to be_valid
    expect(create(:order, ticket_category: create(:ticket_category, price_idr: max_price), quantity: max_quota))
      .to be_persisted
  end

  it "limits the name to 255 characters" do
    expect(build(:ticket_category, name: "a" * 255)).to be_valid
    expect(build(:ticket_category, name: "a" * 256)).not_to be_valid
  end

  describe "#change_quota!" do
    let(:category) { create(:ticket_category, quota: 10, available_count: 6) }

    it "moves the available count by the same amount" do
      category.change_quota!(15)
      expect(category.reload).to have_attributes(quota: 15, available_count: 11)
    end

    it "refuses a quota below the tickets taken" do
      expect { category.change_quota!(3) }
        .to raise_error(ApiError) { |error| expect(error.code).to eq("quota_below_committed") }
      expect(category.reload).to have_attributes(quota: 10, available_count: 6)
    end

    it "refuses a quota that is not valid" do
      [ nil, 0, -1, 12.5, 2**31 ].each do |quota|
        expect { category.reload.change_quota!(quota) }.to raise_error(ActiveRecord::RecordInvalid)
      end
      expect(category.reload).to have_attributes(quota: 10, available_count: 6)
    end
  end

  it "refuses negative stock at the database level" do
    category = create(:ticket_category, quota: 1)
    expect { category.update_column(:available_count, -1) }.to raise_error(ActiveRecord::StatementInvalid)
  end

  it "refuses stock above the quota at the database level" do
    category = create(:ticket_category, quota: 1)
    expect { category.update_column(:available_count, 2) }.to raise_error(ActiveRecord::StatementInvalid)
  end

  it "refuses a free ticket at the database level" do
    category = create(:ticket_category)
    expect { category.update_column(:price_idr, 0) }.to raise_error(ActiveRecord::StatementInvalid)
  end
end
