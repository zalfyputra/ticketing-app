require "rails_helper"

RSpec.describe "Sessions", type: :request do
  let!(:user) { create(:user, email: "budi@example.com", password: "password123") }

  def log_in(email: "budi@example.com", password: "password123")
    post "/api/v1/session", params: { email: email, password: password }, as: :json
  end

  def log_out(headers = {})
    delete "/api/v1/session", headers: headers
  end

  def expect_unauthenticated
    expect(response).to have_http_status(:unauthorized)
    expect(response.parsed_body["error"]).to match(
      "code" => "unauthenticated", "message" => String, "details" => {}
    )
  end

  describe "POST /api/v1/session" do
    it "returns a token for correct credentials" do
      freeze_time
      log_in(email: " BUDI@example.com ")

      expect(response).to have_http_status(:created)
      data = response.parsed_body["data"]
      expect(data["user"]).to eq(
        "id" => user.id, "name" => user.name, "email" => "budi@example.com", "role" => "customer"
      )
      expect(data["token"]).to be_present
      expect(Time.zone.parse(data["expires_at"])).to eq(30.days.from_now)
    end

    it "answers a wrong password and an unknown email identically" do
      log_in(password: "wrong-password")
      expect(response).to have_http_status(:unauthorized)
      expect(response.parsed_body.dig("error", "code")).to eq("invalid_credentials")
      wrong_password_body = response.body

      log_in(email: "nobody@example.com")
      expect(response).to have_http_status(:unauthorized)
      expect(response.body).to eq(wrong_password_body)
    end

    it "rejects a password over the bcrypt limit as invalid credentials" do
      log_in(password: "a" * 100)

      expect(response).to have_http_status(:unauthorized)
    end

    it "requires email and password" do
      post "/api/v1/session", params: { email: "budi@example.com" }, as: :json

      expect(response).to have_http_status(422)
      expect(response.parsed_body.dig("error", "code")).to eq("parameter_missing")
    end

    [ 12345678, true, [ "a" ], { a: "b" }, "null\u0000byte" ].each do |value|
      %i[email password].each do |field|
        it "rejects #{value.inspect} as #{field}" do
          log_in(field => value)

          expect(response).to have_http_status(422)
          expect(response.parsed_body.dig("error", "code")).to eq("validation_failed")
        end
      end
    end

    it "rejects malformed JSON in the standard error shape" do
      post "/api/v1/session", params: "{ nope", headers: { "Content-Type" => "application/json" }

      expect(response).to have_http_status(:bad_request)
      expect(response.parsed_body.dig("error", "code")).to eq("bad_request")
    end

    it "accepts a User-Agent with invalid UTF-8" do
      post "/api/v1/session", params: { email: user.email, password: "password123" }, as: :json,
        headers: { "User-Agent" => "curl\xFF" }

      expect(response).to have_http_status(:created)
    end

    it "limits logins to 10 within 3 minutes" do
      10.times do
        log_in(password: "wrong-password")
        expect(response).to have_http_status(:unauthorized)
      end

      log_in
      expect(response).to have_http_status(:too_many_requests)
      expect(response.parsed_body.dig("error", "code")).to eq("rate_limited")

      travel 3.minutes + 1.second
      log_in
      expect(response).to have_http_status(:created)
    end

    it "never logs the password or the token" do
      token = nil
      log = capture_log do
        log_in
        token = response.parsed_body.dig("data", "token")
        log_out("Authorization" => "Bearer #{token}")
      end

      expect(log).to include("[FILTERED]")
      expect(log).not_to include("password123")
      expect(log).not_to include(token)
    end

    it "keeps the password in malformed JSON out of the log" do
      log = capture_log do
        post "/api/v1/session", params: '{"email":"budi@example.com","password":"hunter2hunter2",}',
          headers: { "Content-Type" => "application/json" }
      end

      expect(response).to have_http_status(:bad_request)
      expect(response.parsed_body["error"]).to match("code" => "bad_request", "message" => String, "details" => {})
      expect(log).not_to include("hunter2hunter2")
      # Proves the parse failure was logged and captured, so the check above cannot pass on an empty log.
      expect(log).to include("Error occurred while parsing request parameters")
    end
  end

  describe "DELETE /api/v1/session" do
    it "revokes only the token used" do
      headers = auth_headers(user)
      other_headers = auth_headers(user)

      log_out(headers)
      expect(response).to have_http_status(:no_content)

      log_out(headers)
      expect_unauthenticated

      log_out(other_headers)
      expect(response).to have_http_status(:no_content)
    end

    [ nil, "Bearer", "Bearer ", "Bearer garbage", "Bearer \xFF\xFE", "Bearer nonce=1", "Basic YTpi", "garbage" ].each do |value|
      it "rejects the Authorization header #{value.inspect}" do
        log_out({ "Authorization" => value }.compact)

        expect_unauthenticated
      end
    end

    it "accepts a token 29 days after login" do
      headers = auth_headers(user)
      travel 29.days
      log_out(headers)

      expect(response).to have_http_status(:no_content)
    end

    it "rejects a token 31 days after login" do
      headers = auth_headers(user)
      travel 31.days
      log_out(headers)

      expect_unauthenticated
    end
  end
end
