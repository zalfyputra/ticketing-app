# shortcut: per-process counters, move to a shared store when running more than one Puma process
RATE_LIMIT_STORE = ActiveSupport::Cache::MemoryStore.new
