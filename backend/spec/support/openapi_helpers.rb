# Shorthand for the specs in spec/openapi, on top of the rswag DSL.
module OpenapiHelpers
  def ref(name) = { "$ref": "#/components/schemas/#{name}" }

  # The schema of a { "data": ... } body, with "meta" when given.
  def body_of(data, **others)
    properties = { data:, **others }
    { type: :object, required: properties.keys, additionalProperties: false, properties: }
  end

  def page_of(name) = body_of({ type: :array, items: ref(name) }, meta: ref(:Meta))

  # Documents one error, and checks that the API answers with exactly the documented body.
  # Errors that share a status become examples of one response, so give them the same description.
  def error_response(status, description, code:, message:, details: {}, &setup)
    body = { error: { code:, message:, details: } }

    response status, description do
      schema ref(:Error)
      example "application/json", code, body
      class_exec(&setup) if setup

      run_test!("answers #{status} #{code}") { expect(response.parsed_body).to eq(body.deep_stringify_keys) }
    end
  end

  def not_found_response(description, &)
    error_response("404", description, code: "not_found", message: "Not found", &)
  end

  # Signs in as `user`, which a spec may override.
  def requires_token
    security [ { bearerAuth: [] } ]
    let(:user) { create(:user) }
    let(:Authorization) { auth_headers(user)["Authorization"] }

    error_response "401", "The token is missing, invalid, or expired",
      code: "unauthenticated", message: "Missing, invalid, or expired token" do
      let(:Authorization) { "Bearer wrong" }
    end
  end

  def requires_role(role)
    requires_token
    let(:user) { create(:user, role:) }

    error_response "403", "The account is not #{role == "organizer" ? "an" : "a"} #{role}",
      code: "forbidden", message: "Requires the #{role} role" do
      let(:user) { create(:user, role: (User.roles.keys - [ role ]).first) }
    end
  end
end

module OpenapiExampleHelpers
  # The request body that "Try it out" fills in for a shared schema.
  def documented_example(name)
    schema = Rswag::Specs.config.get_openapi_spec(nil).dig(:components, :schemas, name)
    schema[:example]&.dup || schema[:properties].transform_values { |property| property[:example] }
  end
end

RSpec.configure do |config|
  config.include OpenapiExampleHelpers, type: :request
  config.extend OpenapiHelpers, type: :request
end
