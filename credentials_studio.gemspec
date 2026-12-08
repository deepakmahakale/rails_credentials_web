require_relative "lib/credentials_studio/version"

Gem::Specification.new do |spec|
  spec.name        = "credentials_studio"
  spec.version     = CredentialsStudio::VERSION
  spec.authors     = ["Your Name"]
  spec.summary     = "A Doppler-style GUI for Rails encrypted credentials."
  spec.description = "Mountable Rails engine that lists, reveals and adds secrets in config/credentials*.yml.enc, " \
                     "with non-secret metadata (types, notes, timestamps) kept alongside for staleness tracking and change requests."
  spec.license     = "MIT"
  spec.required_ruby_version = ">= 3.0"

  spec.files = Dir["{app,config,lib}/**/*", "README.md", "LICENSE"]

  spec.add_dependency "railties", ">= 6.1"
  spec.add_dependency "activesupport", ">= 6.1"
  spec.add_dependency "actionpack", ">= 6.1"
end
