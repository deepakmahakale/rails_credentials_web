module CredentialsStudio
  class Error < StandardError; end
end

require "credentials_studio/version"
require "credentials_studio/configuration"
require "credentials_studio/secret"
require "credentials_studio/environment"
require "credentials_studio/metadata"
require "credentials_studio/engine"

module CredentialsStudio
  class << self
    def config
      @config ||= Configuration.new
    end

    def configure
      yield config
    end
  end
end
