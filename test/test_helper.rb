ENV["RAILS_ENV"] = "test"
ENV.delete("RAILS_MASTER_KEY") # a developer's own key must not leak into the tests

require "tmpdir"
require "fileutils"
require "logger"
require "rails"
require "action_controller/railtie"
require "action_view/railtie"
require "rails_credentials_web"

# A throwaway host app whose root is a temp dir, so every test writes its own
# config/credentials*.yml.enc and config/credentials_meta.yml.
APP_ROOT = Pathname(Dir.mktmpdir("rails_credentials_web"))

class DummyApp < Rails::Application
  config.root = APP_ROOT
  config.eager_load = false
  config.secret_key_base = "x" * 64
  config.hosts.clear
  config.logger = Logger.new(nil)
  config.active_support.deprecation = :silence
  config.action_controller.allow_forgery_protection = false # as in a normal app's test env; CSRF tests turn it on
  config.action_dispatch.show_exceptions = :rescuable       # raise unexpected errors in tests, as a normal app's test env does
  # No load_defaults on purpose: the engine must work with old framework defaults too (e.g. form_with without ids).
end
DummyApp.initialize!
DummyApp.routes.draw { mount RailsCredentialsWeb::Engine, at: "/credentials" }

require "rails/test_help"
Minitest.after_run { FileUtils.rm_rf(APP_ROOT) }

module CredentialsTestHelpers
  # before_setup, so this reset runs before each test's own `setup` blocks.
  def before_setup
    FileUtils.rm_rf(APP_ROOT.join("config"))
    APP_ROOT.join("config/credentials").mkpath
    RailsCredentialsWeb.instance_variable_set(:@config, nil)
    RailsCredentialsWeb.configure do |c|
      c.authorize    = ->(controller) { controller.request.local? } # the default also requires development
      c.current_user = ->(_controller) { "Tester" }
    end
    super
  end

  # name nil is config/credentials.yml.enc ("default").
  def write_credentials(yaml, name = nil)
    content, key = paths_for(name)
    File.write(key, ActiveSupport::EncryptedConfiguration.generate_key) unless File.exist?(key)
    encrypted(content, key).write(yaml)
  end

  def read_credentials(name = nil)
    encrypted(*paths_for(name)).read
  end

  def environment(name = nil)
    RailsCredentialsWeb::Environment.new(name || "default", *paths_for(name))
  end

  def metadata
    RailsCredentialsWeb::Metadata.new(APP_ROOT.join("config/credentials_meta.yml"))
  end

  def write_metadata(hash)
    File.write(APP_ROOT.join("config/credentials_meta.yml"), YAML.dump(hash))
  end

  def read_metadata
    YAML.safe_load(APP_ROOT.join("config/credentials_meta.yml").read)
  end

  def days_ago(days)
    (Time.now.utc - days * 86_400).iso8601
  end

  private

  def paths_for(name)
    if name
      [APP_ROOT.join("config/credentials/#{name}.yml.enc"), APP_ROOT.join("config/credentials/#{name}.key")]
    else
      [APP_ROOT.join("config/credentials.yml.enc"), APP_ROOT.join("config/master.key")]
    end
  end

  def encrypted(content, key)
    ActiveSupport::EncryptedConfiguration.new(config_path: content, key_path: key, env_key: "NO_SUCH_ENV_KEY", raise_if_missing_key: true)
  end
end

ActiveSupport::TestCase.include(CredentialsTestHelpers)
ActionDispatch::IntegrationTest.include(CredentialsTestHelpers)
