class Api::V1::Organizer::SalesController < Api::V1::Organizer::BaseController
  def show
    categories = own_events.find(params[:id]).ticket_categories.with_sales.order(:id)

    render json: { data: { ticket_categories: categories.map { |category| SalesSerializer.call(category) } } }
  end
end
