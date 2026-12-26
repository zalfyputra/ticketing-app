module LogCapture
  # Returns everything written to the Rails log at debug level while the block runs.
  def capture_log
    output = StringIO.new
    logger = ActiveSupport::Logger.new(output, level: :debug)
    Rails.logger.broadcast_to(logger)
    yield
    output.string
  ensure
    Rails.logger.stop_broadcasting_to(logger)
  end
end

RSpec.configure do |config|
  config.include LogCapture
end
