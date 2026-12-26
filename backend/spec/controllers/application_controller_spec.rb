require "rails_helper"

RSpec.describe ApplicationController, type: :controller do
  controller do
    before_action -> { require_role!(:organizer) }, only: :index

    def index = head(:ok)

    def show
      case params[:id]
      when "missing" then User.find(0)
      when "duplicate" then raise ActiveRecord::RecordNotUnique, "secret SQL"
      when "api_error" then raise ApiError.new("sold_out", status: 409, message: "Sold out", details: { left: 0 })
      end
    end
  end

  def error = response.parsed_body["error"]

  describe "require_role!" do
    it "allows the matching role" do
      request.headers.merge!(auth_headers(create(:user, :organizer)))
      get :index

      expect(response).to have_http_status(:ok)
    end

    it "forbids any other role" do
      request.headers.merge!(auth_headers(create(:user)))
      get :index

      expect(response).to have_http_status(:forbidden)
      expect(error["code"]).to eq("forbidden")
    end

    it "asks an anonymous caller to authenticate first" do
      get :index

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "error rendering" do
    before { request.headers.merge!(auth_headers(create(:user))) }

    it "renders ApiError with its own status, code, and details" do
      get :show, params: { id: "api_error" }

      expect(response).to have_http_status(:conflict)
      expect(error).to eq("code" => "sold_out", "message" => "Sold out", "details" => { "left" => 0 })
    end

    it "renders RecordNotFound as 404" do
      get :show, params: { id: "missing" }

      expect(response).to have_http_status(:not_found)
      expect(error["code"]).to eq("not_found")
    end

    it "renders RecordNotUnique as 409 without database details" do
      get :show, params: { id: "duplicate" }

      expect(response).to have_http_status(:conflict)
      expect(error["code"]).to eq("conflict")
      expect(response.body).not_to include("secret SQL")
    end
  end
end
