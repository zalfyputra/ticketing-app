class Api::V1::SessionsController < ApplicationController
  allow_unauthenticated_access only: :create

  rate_limit to: 10, within: 3.minutes, only: :create, store: RATE_LIMIT_STORE, with: -> {
    raise ApiError.new("rate_limited", status: 429, message: "Too many login attempts, try again later")
  }

  def create
    credentials = string_params(:email, :password)
    params.require(%i[email password])

    user = User.authenticate_by(credentials)
    raise ApiError.new("invalid_credentials", status: 401, message: "Email or password is incorrect") unless user

    render_new_session_for(user)
  end

  def destroy
    Current.session.destroy!
    head :no_content
  end
end
