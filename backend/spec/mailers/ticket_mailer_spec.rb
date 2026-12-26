require "rails_helper"

RSpec.describe TicketMailer do
  let(:customer) { create(:user, name: "<b>Budi</b>", email: "budi@example.com") }
  let(:event) do
    create(:event, title: "Rock & <script>Roll</script>", venue: "<i>GBK</i>", starts_at: Time.utc(2027, 3, 5, 18, 30))
  end
  let(:order) { create(:order, customer:, ticket_category: create(:ticket_category, event:, name: "<u>VIP</u>"), quantity: 2) }
  let!(:tickets) { create_list(:ticket, 2, order:) }
  let(:mail) { described_class.e_ticket(order) }

  it "goes to the customer as HTML and text" do
    expect(mail.to).to eq([ "budi@example.com" ])
    expect(mail.subject).to eq("Your e-tickets for Rock & <script>Roll</script>")
    expect(mail.html_part).to be_present
    expect(mail.text_part).to be_present
  end

  it "lists the event, venue, time in WIB, and codes in both parts" do
    [ mail.html_part, mail.text_part ].each do |part|
      expect(part.decoded).to include("Saturday, 6 March 2027, 01:30 WIB", "Jakarta", *tickets.map(&:code))
    end
    expect(mail.text_part.decoded).to include("Rock & <script>Roll</script>", "<i>GBK</i>", "<u>VIP</u>", "<b>Budi</b>")
  end

  it "escapes customer and organizer text in HTML" do
    html = mail.html_part.decoded

    expect(html).to include("Rock &amp; &lt;script&gt;", "&lt;i&gt;GBK", "&lt;u&gt;VIP", "&lt;b&gt;Budi")
    expect(html).not_to match(/<script>|<i>|<u>|<b>/)
  end

  it "keeps line breaks in the title out of the headers" do
    event.update!(title: "Rock\r\nBcc: evil@example.com")

    expect(mail.subject).to eq("Your e-tickets for Rock Bcc: evil@example.com")
    expect(Mail.new(mail.encoded).bcc).to be_blank
  end
end
