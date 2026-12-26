require "rails_helper"

RSpec.describe "Unknown paths", type: :request do
  %i[get post put patch delete options].each do |verb|
    it "answers #{verb.upcase} with a JSON 404" do
      [ "/unknown", "/unknown.html", "/api/v1/unknown", "/api-docs/unknown" ].each do |path|
        process(verb, path)

        expect(response).to have_http_status(:not_found)
        expect(response.parsed_body).to eq("error" => { "code" => "not_found", "message" => "Not found", "details" => {} })
      end
    end
  end

  it "answers a known path with an unknown method with a JSON 404" do
    [ "/", "/up", "/api/v1/events" ].each do |path|
      delete path

      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body.dig("error", "code")).to eq("not_found")
    end
  end

  it "answers a malformed or non-JSON Accept header with a JSON 404" do
    [ "garbage", "text/html" ].each do |accept|
      get "/unknown", headers: { "Accept" => accept }

      expect(response).to have_http_status(:not_found)
      expect(response.media_type).to eq("application/json")
      expect(response.parsed_body.dig("error", "code")).to eq("not_found")
    end
  end

  it "answers HEAD with 404" do
    head "/unknown"
    expect(response).to have_http_status(:not_found)
  end

  it "redirects the root to the API docs" do
    get "/"
    expect(response).to redirect_to("/api-docs")
  end

  it "keeps serving the API docs" do
    [ "/api-docs/index.html", "/api-docs/v1/swagger.yaml" ].each do |path|
      get path
      expect(response).to have_http_status(:ok)
    end
  end
end
