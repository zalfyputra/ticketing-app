class Api::V1::Organizer::EventsController < Api::V1::Organizer::BaseController
  include Pagination

  TIME_FORMAT = /\A\d{4}-\d\d-\d\d(T\d\d:\d\d(:\d\d(\.\d{1,9})?)?(Z|[+-][01]\d:[0-5]\d)?)?\z/

  def index
    records, meta = paginate(own_events.order(created_at: :desc, id: :desc))

    render json: { data: records.map { |event| EventSerializer.call(event) }, meta: meta }
  end

  def show
    event = own_events.find(params[:id])
    categories = event.ticket_categories.order(:id).map { |category| category_json(category) }

    render json: { data: EventSerializer.call(event).merge(ticket_categories: categories) }
  end

  def create
    render status: :created, json: { data: EventSerializer.call(own_events.create!(event_params)) }
  end

  def update
    event = own_events.find(params[:id])
    event.update!(event_params)

    render json: { data: EventSerializer.call(event) }
  end

  def publish
    event = own_events.find(params[:id])
    event.publish!

    render json: { data: EventSerializer.call(event) }
  end

  private
    # Leaves out status, which only publish may change.
    def event_params
      string_params(*sent(:title, :event_type, :performer, :venue, :city))
        .merge(time_params(*sent(:starts_at, :sale_starts_at, :sale_ends_at)))
        .merge(integer_params(*sent(:max_tickets_per_customer)))
    end

    # Rails would read "Monday" as today and February 30 as March 2.
    def time_params(*keys)
      string_params(*keys).each do |key, value|
        next if value.nil?

        reject_param!(key, "must be an ISO 8601 date and time") unless value.match?(TIME_FORMAT)
        DateTime.iso8601(value)
      rescue Date::Error
        reject_param!(key, "is not a real date and time")
      end
    end
end
