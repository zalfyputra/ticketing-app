module ErrorRendering
  extend ActiveSupport::Concern

  included do
    rescue_from ApiError do |error|
      render_error(error.code, status: error.status, message: error.message, details: error.details)
    end

    rescue_from ActiveRecord::RecordInvalid do |error|
      render_error("validation_failed", status: 422, message: "Validation failed", details: error.record.errors.to_hash)
    end

    rescue_from ActiveRecord::RecordNotUnique do
      render_error("conflict", status: 409, message: "Conflicts with an existing record")
    end

    rescue_from ActiveRecord::RecordNotFound do
      render_error("not_found", status: 404, message: "Not found")
    end

    rescue_from ActionController::ParameterMissing do |error|
      render_error("parameter_missing", status: 422, message: "Missing parameter: #{error.param}")
    end
  end

  private
    # Rails parses the body before rescue_from applies, so unparseable requests are rescued here.
    def process_action(*)
      super
    rescue ActionDispatch::Http::Parameters::ParseError, ActionController::BadRequest
      render_error("bad_request", status: 400, message: "Malformed request")
    end

    def render_error(code, status:, message:, details: {})
      render json: { error: { code: code, message: message, details: details } }, status: status
    end
end
