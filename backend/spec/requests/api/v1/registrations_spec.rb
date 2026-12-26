require "rails_helper"

RSpec.describe "Registrations", type: :request do
  let(:valid_params) { { name: "Budi", email: "budi@example.com", password: "password123" } }

  def register(params)
    post "/api/v1/registrations", params: params, as: :json
  end

  it "creates a customer and returns a usable token" do
    freeze_time
    register(valid_params)

    expect(response).to have_http_status(:created)
    data = response.parsed_body["data"]
    expect(data["user"]).to eq(
      "id" => User.last.id, "name" => "Budi", "email" => "budi@example.com", "role" => "customer"
    )
    expect(data["token"]).to be_present
    expect(Time.zone.parse(data["expires_at"])).to eq(30.days.from_now)
    expect(response.body).not_to include("password_digest")

    delete "/api/v1/session", headers: { "Authorization" => "Bearer #{data["token"]}" }
    expect(response).to have_http_status(:no_content)
  end

  it "ignores a role sent by the client" do
    register(valid_params.merge(role: "organizer"))

    expect(response).to have_http_status(:created)
    expect(User.last.role).to eq("customer")
  end

  it "rejects an email already used in different case" do
    create(:user, email: "budi@example.com")
    register(valid_params.merge(email: "BUDI@Example.com"))

    expect(response).to have_http_status(422)
    expect(response.parsed_body.dig("error", "code")).to eq("validation_failed")
    expect(response.parsed_body.dig("error", "details", "email")).to be_present
  end

  it "rejects a 7 character password" do
    register(valid_params.merge(password: "1234567"))

    expect(response).to have_http_status(422)
    expect(response.parsed_body.dig("error", "code")).to eq("validation_failed")
    expect(response.parsed_body.dig("error", "details", "password")).to be_present
  end

  it "reports every missing field" do
    register({})

    expect(response).to have_http_status(422)
    expect(response.parsed_body.dig("error", "details").keys).to include("name", "email", "password")
  end

  [ 12345678, true, [ "a" ], { a: "b" }, "null\u0000byte" ].each do |value|
    %i[name email password].each do |field|
      it "rejects #{value.inspect} as #{field}" do
        expect { register(valid_params.merge(field => value)) }.not_to change(User, :count)

        expect(response).to have_http_status(422)
        expect(response.parsed_body.dig("error", "code")).to eq("validation_failed")
        expect(response.parsed_body.dig("error", "details", field.to_s)).to be_present
      end
    end
  end

  # Random text, because PostgreSQL compresses repeated characters enough to index them.
  it "rejects a name or email that is too long" do
    text = SecureRandom.alphanumeric(20_000)

    { name: text, email: "#{text}@example.com" }.each do |field, value|
      expect { register(valid_params.merge(field => value)) }.not_to change(User, :count)

      expect(response).to have_http_status(422)
      expect(response.parsed_body.dig("error", "code")).to eq("validation_failed")
      expect(response.parsed_body.dig("error", "details").keys).to eq([ field.to_s ])
    end
  end

  it "limits registrations to 10 within 3 minutes" do
    10.times do
      register({})
      expect(response).to have_http_status(422)
    end

    expect { register(valid_params) }.not_to change(User, :count)
    expect(response).to have_http_status(:too_many_requests)
    expect(response.parsed_body.dig("error", "code")).to eq("rate_limited")

    travel 3.minutes + 1.second
    register(valid_params)
    expect(response).to have_http_status(:created)
  end

  it "rejects malformed JSON in the standard error shape" do
    post "/api/v1/registrations", params: "{ nope", headers: { "Content-Type" => "application/json" }

    expect(response).to have_http_status(:bad_request)
    expect(response.parsed_body["error"]).to match("code" => "bad_request", "message" => String, "details" => {})
  end

  it "keeps the password in malformed JSON out of the log" do
    log = capture_log do
      post "/api/v1/registrations", params: '{"email":"budi@example.com","password":"hunter2hunter2",}',
        headers: { "Content-Type" => "application/json" }
    end

    expect(response).to have_http_status(:bad_request)
    expect(response.parsed_body["error"]).to match("code" => "bad_request", "message" => String, "details" => {})
    expect(log).not_to include("hunter2hunter2")
    # Proves the parse failure was logged and captured, so the check above cannot pass on an empty log.
    expect(log).to include("Error occurred while parsing request parameters")
  end

  it "rejects invalid UTF-8 with a 4xx" do
    body = "{\"name\":\"Budi\",\"email\":\"a\xFF@example.com\",\"password\":\"password123\"}"
    post "/api/v1/registrations", params: body, headers: { "Content-Type" => "application/json" }

    expect(response.status).to be_between(400, 499)
    expect(response.parsed_body.dig("error", "code")).to be_present
  end
end
