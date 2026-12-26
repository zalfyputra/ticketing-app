Rswag::Ui.configure do |config|
  config.openapi_endpoint "/api-docs/v1/swagger.yaml", "Event Ticketing API v1"
  # Otherwise the page of a public host sends its address to validator.swagger.io.
  config.config_object[:validatorUrl] = nil
end
