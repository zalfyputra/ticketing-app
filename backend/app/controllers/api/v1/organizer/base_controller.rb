class Api::V1::Organizer::BaseController < ApplicationController
  before_action -> { require_role!(:organizer) }

  private
    # Another organizer's event is a 404, the same as an unknown id.
    def own_events
      Current.user.events
    end

    # The keys the request sent, so a PATCH leaves the others alone.
    def sent(*keys)
      keys.select { |key| params.key?(key) }
    end

    # Rejects numbers sent as strings and decimals, which the models would accept or round.
    # The models check the range and null.
    def integer_params(*keys)
      keys.index_with do |key|
        value = params[key]
        next value if value.nil? || value.is_a?(Integer)

        reject_param!(key, "must be a whole number")
      end
    end

    def reject_param!(key, message)
      raise ApiError.new("validation_failed", status: 422, message: "Validation failed", details: { key => [ message ] })
    end

    def category_json(category)
      TicketCategorySerializer.call(category).merge(quota: category.quota)
    end
end
