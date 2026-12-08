require "open3"

module CredentialsStudio
  class Configuration
    # Who may open the studio. Receives the controller; return true to allow.
    # Default: development only, and only from this machine.
    attr_accessor :authorize

    # Who is making the change (recorded in metadata). Receives the controller.
    # Default: your `git config user.name`, falling back to $USER.
    attr_accessor :current_user

    # Where non-secret metadata (types, notes, timestamps) is stored.
    # Relative to Rails.root. Safe to commit: it never contains values.
    attr_accessor :metadata_path

    # Secrets not changed for this long are flagged as stale in the UI.
    attr_accessor :stale_after

    def initialize
      @authorize     = ->(controller) { Rails.env.development? && controller.request.local? }
      @current_user  = ->(_controller) { Configuration.git_user }
      @metadata_path = "config/credentials_studio.yml"
      @stale_after   = 90 * 24 * 60 * 60 # 90 days, in seconds
    end

    def self.git_user
      name, status = Open3.capture2("git", "config", "user.name")
      status.success? && !name.strip.empty? ? name.strip : ENV["USER"]
    rescue StandardError
      ENV["USER"]
    end
  end
end
