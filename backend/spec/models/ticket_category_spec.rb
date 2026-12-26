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
