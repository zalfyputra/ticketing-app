require "rails_helper"

RSpec.describe User do
  it "defaults to the customer role" do
    expect(described_class.new.role).to eq("customer")
  end

  it "rejects unknown roles" do
    expect(build(:user, role: "admin")).not_to be_valid
    expect(build(:user, :organizer)).to be_valid
  end

  it "normalizes email with strip and downcase" do
    expect(build(:user, email: " Budi@Example.COM ").email).to eq("budi@example.com")
  end

  it "validates the email format" do
    expect(build(:user, email: "not-an-email")).not_to be_valid
  end

  it "requires a name" do
    expect(build(:user, name: " ")).not_to be_valid
  end

  it "limits the name and email to 255 characters" do
    expect(build(:user, name: "a" * 255, email: "#{"a" * 243}@example.com")).to be_valid
    expect(build(:user, name: "a" * 256)).not_to be_valid
    expect(build(:user, email: "#{"a" * 244}@example.com")).not_to be_valid
  end

  it "requires a password of at least 8 characters" do
    expect(build(:user, password: "1234567")).not_to be_valid
    expect(build(:user, password: "12345678")).to be_valid
  end

  it "stays valid when reloaded without a password" do
    expect(described_class.find(create(:user).id)).to be_valid
  end
end
