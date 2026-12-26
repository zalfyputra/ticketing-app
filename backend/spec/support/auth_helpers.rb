module AuthHelpers
  def auth_headers(user)
    { "Authorization" => "Bearer #{user.sessions.create!.token}" }
  end
end

RSpec.configure do |config|
  config.include AuthHelpers
end
