require_relative "lib/rails_credentials_web/version"

Gem::Specification.new do |spec|
  spec.name        = "rails_credentials_web"
  spec.version     = RailsCredentialsWeb::VERSION
  spec.authors     = ["Deepak Mahakale"]
  spec.summary     = "A web UI for Rails encrypted credentials."
  spec.description = "Mountable Rails engine that lists, reveals, adds and edits secrets in config/credentials*.yml.enc, " \
                     "with non-secret metadata (types, notes, timestamps) kept alongside for staleness tracking and change requests."
  spec.license     = "MIT"
  spec.homepage    = "https://github.com/deepakmahakale/rails_credentials_web"
  spec.required_ruby_version = ">= 3.1"

  spec.metadata = {
    "changelog_uri"         => "#{spec.homepage}/blob/master/CHANGELOG.md",
    "bug_tracker_uri"       => "#{spec.homepage}/issues",
    "rubygems_mfa_required" => "true"
  }

  spec.files = Dir["{app,config,lib}/**/*", "README.md", "CHANGELOG.md", "LICENSE"]

  spec.add_dependency "railties", ">= 7.1"
  spec.add_dependency "activesupport", ">= 7.1"
  spec.add_dependency "actionpack", ">= 7.1"
end
