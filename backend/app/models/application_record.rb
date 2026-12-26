class ApplicationRecord < ActiveRecord::Base
  primary_abstract_class

  # The largest value a PostgreSQL integer column holds.
  MAX_INTEGER = 2**31 - 1
end
