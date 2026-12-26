class Api::V1::RegistrationsController < ApplicationController
  allow_unauthenticated_access

  def create
    render_new_session_for(User.create!(string_params(:name, :email, :password)))
  end
end
