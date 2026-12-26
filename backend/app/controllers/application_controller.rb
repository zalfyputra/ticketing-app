class ApplicationController < ActionController::API
  include ErrorRendering
  include Authentication

  private
    # Returns raw params, rejecting JSON numbers, arrays, objects, and text PostgreSQL cannot store.
    def string_params(*keys)
      keys.index_with do |key|
        value = params[key]
        next value if value.nil? || (value.is_a?(String) && value.valid_encoding? && value.exclude?("\0"))

        raise ApiError.new("validation_failed", status: 422, message: "Validation failed",
          details: { key => [ "must be a valid string" ] })
      end
    end
end
