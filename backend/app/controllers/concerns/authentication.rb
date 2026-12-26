module Authentication
  extend ActiveSupport::Concern

  include ActionController::HttpAuthentication::Token::ControllerMethods

  included do
    before_action :require_authentication
  end

  class_methods do
    def allow_unauthenticated_access(only: nil)
      skip_before_action :require_authentication, only: only
    end
  end

  private
    def require_authentication
      Current.session = find_session_by_token
      return if Current.session

      raise ApiError.new("unauthenticated", status: 401, message: "Missing, invalid, or expired token")
    end

    def find_session_by_token
      # Header parsing and PostgreSQL raise on invalid UTF-8, and real tokens are always ASCII.
      return unless request.authorization&.ascii_only?

      authenticate_with_http_token { |token, _options| Session.active.find_by(token: token) }
    end

    def require_role!(role)
      return if Current.user&.role == role.to_s

      raise ApiError.new("forbidden", status: 403, message: "Requires the #{role} role")
    end

    def render_new_session_for(user)
      # Headers can carry bytes that are not valid UTF-8, which PostgreSQL rejects.
      user_agent = String.new(request.user_agent.to_s, encoding: Encoding::UTF_8).scrub
      session = user.sessions.create!(user_agent: user_agent, ip_address: request.remote_ip)

      render status: :created, json: {
        data: { user: UserSerializer.call(user), token: session.token, expires_at: session.expires_at }
      }
    end
end
