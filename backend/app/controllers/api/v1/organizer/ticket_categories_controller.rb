class Api::V1::Organizer::TicketCategoriesController < Api::V1::Organizer::BaseController
  def create
    category = event.ticket_categories.create!(string_params(:name).merge(integer_params(:price_idr, :quota)))

    render status: :created, json: { data: category_json(category) }
  end

  def update
    category = event.ticket_categories.find(params[:id])
    details = string_params(*sent(:name)).merge(integer_params(*sent(:price_idr)))
    quota = integer_params(*sent(:quota))

    TicketCategory.transaction do
      category.change_quota!(quota[:quota]) if quota.any?
      category.update!(details)
    end

    render json: { data: category_json(category) }
  end

  private
    def event
      own_events.find(params[:event_id])
    end
end
