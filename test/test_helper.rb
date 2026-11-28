ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"

# Overwrite anything loaded from .env so tests never use real settings
%w[
  ANTHROPIC_API_KEY GOOGLE_DRIVE_FOLDER_ID GOOGLE_SHEET_ID
  GOOGLE_OAUTH_CLIENT_ID GOOGLE_OAUTH_CLIENT_SECRET GOOGLE_OAUTH_REFRESH_TOKEN
].each { |key| ENV[key] = "test_#{key.downcase}" }

require "rails/test_help"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    # Add more helper methods to be used by all tests here...
  end
end
