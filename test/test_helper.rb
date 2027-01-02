ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require "ruby_llm/test_helper"
require_relative "support/lock_helpers"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    include FactoryBot::Syntax::Methods
    include RubyLLM::TestHelper

    setup { prevent_stray_requests }
  end
end

module ActionDispatch
  class IntegrationTest
    # rate_limit counters must not leak between tests
    setup { ApplicationController.cache_store.clear }
  end
end
