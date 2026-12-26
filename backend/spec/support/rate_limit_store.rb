RSpec.configure do |config|
  config.before { RATE_LIMIT_STORE.clear }
end
