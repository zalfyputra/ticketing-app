class Api::V1::EventsController < ApplicationController
  include Pagination

  allow_unauthenticated_access

  def index
    events = Event.published.where(starts_at: Time.current..).order(:starts_at, :id)
    events = events.where(event_type: event_type_param) if params.key?(:event_type)
    records, meta = paginate(events)

    render json: { data: records.map { |event| EventSerializer.call(event) }, meta: meta }
  end

  def show
    event = Event.published.find(params[:id])
    categories = event.ticket_categories.order(:id).map { |category| TicketCategorySerializer.call(category) }

    render json: { data: EventSerializer.call(event).merge(ticket_categories: categories) }
  end

  private
    def event_type_param
      type = params[:event_type]
      return type if Event::TYPES.include?(type)

      raise ApiError.new("invalid_event_type", status: 422,
        message: "Event type must be one of: #{Event::TYPES.join(", ")}")
    end
end
