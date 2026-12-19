require "open3"

module RailsCredentialsWeb
  class Configuration
    # Who may open the UI. Receives the controller; return true to allow.
    # Default: development only, and only from this machine.
    attr_accessor :authorize

    # Who is making the change (recorded in metadata). Receives the controller.
    # Default: your `git config user.name`, falling back to $USER.
    attr_accessor :current_user

    # Where non-secret metadata (types, notes, timestamps) is stored.
    # Relative to Rails.root. Safe to commit: it never contains values.
    # Its `stale_after_days:` section also sets when secrets are flagged as stale.
    attr_accessor :metadata_path

    # The activity log: who added, changed or deleted which secret, and when. Never
    # values. Relative to Rails.root; meant to be committed.
    attr_accessor :activity_path

    # Where change requests are saved, relative to Rails.root. Meant to be committed.
    attr_accessor :requests_path

    # Credentials files whose changes must go through a change request, by name
    # ("default" is config/credentials.yml.enc): e.g. %w[production], or true for all.
    attr_accessor :require_approval_for

    def initialize
      @authorize     = ->(controller) { Rails.env.development? && Configuration.local_request?(controller.request) }
      @current_user  = ->(_controller) { Configuration.git_user }
      @metadata_path = "config/credentials_meta.yml"
      @activity_path = "config/credentials_activity.jsonl"
      @requests_path = "config/credentials_requests"
      @require_approval_for = []
    end

    def approval_required?(env_name)
      require_approval_for == true || Array(require_approval_for).map(&:to_s).include?(env_name.to_s)
    end

    # From this machine. If the app has turned off Rails' host check (config.hosts.clear),
    # the Host header must be local too, or a DNS-rebinding page could read secrets.
    def self.local_request?(request)
      request.local? && (Rails.application.config.hosts&.any? || request.host.in?(%w[localhost 127.0.0.1 ::1 [::1]]) ||
                         request.host.end_with?(".localhost"))
    end

    def self.git_user
      name, status = Open3.capture2("git", "config", "user.name")
      status.success? && !name.strip.empty? ? name.strip : ENV["USER"]
    rescue StandardError
      ENV["USER"]
    end
  end
end
