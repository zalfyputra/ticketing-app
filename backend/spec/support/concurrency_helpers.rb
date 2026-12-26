module ConcurrencyHelpers
  # Runs the block once per item, each in its own thread and connection, all released together.
  # Returns "sold_out"-style codes for domain errors and the exception itself for anything else.
  def race(items)
    barrier = Concurrent::CyclicBarrier.new(items.size)
    threads = items.map do |item|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do |connection|
          connection.select_value("SELECT 1")
          raise "threads did not start together" unless barrier.wait(10)

          yield item
        end
      rescue ApiError => error
        error.code
      rescue StandardError => error
        error
      end
    end
    threads.map(&:value)
  end
end

RSpec.configure do |config|
  config.include ConcurrencyHelpers
end
