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

  # Runs the block in a transaction, starts the waiter in a thread, and commits only once the waiter is
  # blocked by a lock the block took. Returns the waiter's result, or the code of its domain error.
  def while_blocked(waiter)
    thread = nil
    ActiveRecord::Base.transaction do
      yield
      thread = Thread.new do
        ActiveRecord::Base.connection_pool.with_connection { waiter.call }
      rescue ApiError => error
        error.code
      end
      wait_until_blocking
    end
    thread.value
  end

  private

  def wait_until_blocking
    deadline = 10.seconds.from_now
    connection = ActiveRecord::Base.connection
    until connection.select_value("SELECT EXISTS (SELECT 1 FROM pg_stat_activity WHERE pg_backend_pid() = ANY (pg_blocking_pids(pid)))")
      raise "nothing was blocked" if Time.current > deadline

      # Activity is otherwise a snapshot kept for the whole transaction.
      connection.execute("SELECT pg_stat_clear_snapshot()")
      sleep 0.01
    end
  end
end

RSpec.configure do |config|
  config.include ConcurrencyHelpers
end
