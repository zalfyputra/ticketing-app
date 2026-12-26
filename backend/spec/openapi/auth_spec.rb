require "swagger_helper"

RSpec.describe "Auth", type: :request do
  path "/api/v1/registrations" do
    post "Sign up as a customer" do
      tags "Auth"
      description "Also logs in. Needs no token. Every new account is a customer. " \
        "At most 10 attempts per 3 minutes from one address."
      consumes "application/json"
      produces "application/json"
      parameter name: :body, in: :body, required: true, schema: {
        type: :object, required: %i[name email password],
        properties: {
          name: { type: :string, minLength: 1, maxLength: 255, example: "Sari Wulandari" },
          email: { type: :string, format: :email, maxLength: 255, example: "sari@example.com",
            description: "Must not have an account yet." },
          password: { type: :string, format: :password, minLength: 8, maxLength: 72, example: "correct-horse-battery" }
        }
      }
      let(:body) { { name: "Sari Wulandari", email: "sari@example.com", password: "correct-horse-battery" } }

      response "201", "Signed up" do
        schema body_of(ref(:Session))
        run_test!
      end

      error_response "422", "A field is invalid", code: "validation_failed", message: "Validation failed",
        details: { email: [ "has already been taken" ] } do
        before { create(:user, email: "sari@example.com") }
      end

      error_response "429", "Too many attempts",
        code: "rate_limited", message: "Too many registration attempts, try again later" do
        before { 10.times { post "/api/v1/registrations" } }
      end
    end
  end

  path "/api/v1/session" do
    post "Log in" do
      tags "Auth"
      description "Needs no token. At most 10 attempts per 3 minutes from one address."
      consumes "application/json"
      produces "application/json"
      parameter name: :body, in: :body, required: true, schema: {
        type: :object, required: %i[email password],
        properties: {
          email: { type: :string, format: :email, example: "sari@example.com" },
          password: { type: :string, format: :password, example: "correct-horse-battery" }
        }
      }
      let(:body) { { email: "sari@example.com", password: "correct-horse-battery" } }
      before { create(:user, **body) }

      response "201", "Logged in" do
        schema body_of(ref(:Session))
        run_test!
      end

      error_response "401", "The email or password is wrong",
        code: "invalid_credentials", message: "Email or password is incorrect" do
        before { User.sole.update!(password: "something-else") }
      end

      error_response "422", "The email or password is missing",
        code: "parameter_missing", message: "Missing parameter: password" do
        before { body.delete(:password) }
      end

      error_response "429", "Too many attempts",
        code: "rate_limited", message: "Too many login attempts, try again later" do
        before { 10.times { post "/api/v1/session" } }
      end
    end

    delete "Log out" do
      tags "Auth"
      description "Revokes the token that sent the request."
      produces "application/json"
      requires_token

      response "204", "Logged out" do
        run_test! { expect(user.sessions.reload).to be_empty }
      end
    end
  end
end
