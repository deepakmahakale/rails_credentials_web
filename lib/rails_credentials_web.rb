module RailsCredentialsWeb
  class Error < StandardError; end
  class InvalidSecret < Error; end # bad input from the form; shown to the user, never a bug
end

require "rails_credentials_web/version"
require "rails_credentials_web/configuration"
require "rails_credentials_web/secret"
require "rails_credentials_web/environment"
require "rails_credentials_web/metadata"
require "rails_credentials_web/activity"
require "rails_credentials_web/change_request"
require "rails_credentials_web/check"
require "rails_credentials_web/engine"

module RailsCredentialsWeb
  class << self
    def config
      @config ||= Configuration.new
    end

    def configure
      yield config
    end
  end
end
