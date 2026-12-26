class Api::V1::OrdersController < ApplicationController
  include Pagination

  before_action -> { require_role!(:customer) }

  # Declared after authentication, because the limit is counted per user.
  rate_limit to: 10, within: 1.minute, only: :create, by: -> { Current.user.id }, store: RATE_LIMIT_STORE, with: -> {
    raise ApiError.new("rate_limited", status: 429, message: "Too many order requests, try again later")
  }

  def index
    records, meta = paginate(own_orders.includes(:event, :ticket_category, :tickets).order(created_at: :desc, id: :desc))

    render json: { data: records.map { |order| OrderSerializer.call(order) }, meta: meta }
  end

  def show
    render json: { data: OrderSerializer.call(own_orders.find(params[:id])) }
  end

  def create
    result = Orders::Checkout.call(
      customer: Current.user,
      event: Event.published.find(params[:event_id]),
      ticket_category_id: ticket_category_id_param,
      quantity: params[:quantity],
      idempotency_key: idempotency_key_header
    )

    render status: (result.replayed ? :ok : :created), json: { data: OrderSerializer.call(result.order) }
  end

  def cancel
    order = own_orders.find(params[:id])
    unless Orders::Release.call(order, to: "cancelled")
      raise ApiError.new("order_not_cancellable", status: 409, message: "Only a pending order can be cancelled")
    end

    render json: { data: OrderSerializer.call(order.reload) }
  end

  private
    def own_orders
      Order.where(customer: Current.user)
    end

    def ticket_category_id_param
      id = params[:ticket_category_id]
      # Compared as bytes, because matching text that is not valid UTF-8 raises.
      return id if id.to_s.b.match?(/\A\d+\z/)

      raise ApiError.new("validation_failed", status: 422, message: "Validation failed",
        details: { ticket_category_id: [ "must be a ticket category id" ] })
    end

    # Headers can carry bytes that PostgreSQL rejects.
    def idempotency_key_header
      key = String.new(request.headers["Idempotency-Key"].to_s, encoding: Encoding::UTF_8)
      return key if key.valid_encoding? && key.exclude?("\0")

      raise ApiError.new("idempotency_key_invalid", status: 422, message: "Idempotency key must be valid text.")
    end
end
