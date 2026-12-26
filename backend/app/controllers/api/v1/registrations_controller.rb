class Api::V1::RegistrationsController < ApplicationController
  allow_unauthenticated_access

  rate_limit to: 10, within: 3.minutes, only: :create, store: RATE_LIMIT_STORE, with: -> {
    raise ApiError.new("rate_limited", status: 429, message: "Too many registration attempts, try again later")
  }

  def create
    render_new_session_for(User.create!(string_params(:name, :email, :password)))
  end
end
