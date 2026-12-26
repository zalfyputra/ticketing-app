class ErrorsController < ApplicationController
  allow_unauthenticated_access

  def not_found
    render_error("not_found", status: 404, message: "Not found")
  end
end
