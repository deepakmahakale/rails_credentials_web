require "test_helper"

class SecurityTest < ActionDispatch::IntegrationTest
  def request_for(url, remote_addr: "127.0.0.1")
    ActionDispatch::Request.new(Rack::MockRequest.env_for(url, "REMOTE_ADDR" => remote_addr))
  end

  def with_hosts(hosts)
    previous = Rails.application.config.hosts.dup
    Rails.application.config.hosts.replace(hosts)
    yield
  ensure
    Rails.application.config.hosts.replace(previous)
  end

  test "nil hosts uses the same local-only fallback as an empty list" do
    config = Rails.application.config
    previous = config.hosts
    config.hosts = nil

    assert RailsCredentialsWeb::Configuration.local_request?(request_for("http://localhost/credentials"))
    refute RailsCredentialsWeb::Configuration.local_request?(request_for("http://example.org/credentials"))
  ensure
    config.hosts = previous
  end

  test "with the host check off, only a local Host header counts as local (DNS rebinding)" do
    with_hosts([]) do
      local = RailsCredentialsWeb::Configuration.method(:local_request?)
      assert local.(request_for("http://localhost:3000/credentials"))
      assert local.(request_for("http://127.0.0.1:3000/credentials"))
      assert local.(request_for("http://myapp.localhost/credentials"))
      refute local.(request_for("http://rebind.attacker.example/credentials"))
      refute local.(request_for("http://localhost/credentials", remote_addr: "8.8.8.8"))
    end
  end

  test "with the host check on, Rails already blocks unknown hosts, so any Host is fine" do
    with_hosts(["myapp.test"]) do
      assert RailsCredentialsWeb::Configuration.local_request?(request_for("http://myapp.test/credentials"))
    end
  end

  test "submitted values are filtered from logged params" do
    write_credentials("a: 1\n")
    post "/credentials/default", params: { secret: { key: "token", type: "string", value: "sk_live_123", note: "n" } }
    assert_equal "[FILTERED]", request.filtered_parameters.dig("secret", "value")
    assert_equal "token", request.filtered_parameters.dig("secret", "key")
  end

  test "list items typed into the form never make YAML load Ruby classes" do
    # unsafe_load would resolve `!ruby/class` names, autoloading (running) app code.
    lazy = APP_ROOT.join("lazy_probe.rb")
    lazy.write("$lazy_probe_loaded = true\nclass SecurityTest::LazyProbe; end\n")
    SecurityTest.autoload(:LazyProbe, lazy.to_s)

    write_credentials("scopes: [read]\n")
    item = "!ruby/class SecurityTest::LazyProbe"
    environment.update("scopes", ["read", item])
    assert_nil $lazy_probe_loaded, "a typed YAML tag must not load a Ruby class"
    assert_equal ["read", item], YAML.safe_load(read_credentials)["scopes"]
  end

  test "files whose names the routes can't serve aren't listed" do
    write_credentials("a: 1\n", "staging")
    File.write(APP_ROOT.join("config/credentials/staging.eu.yml.enc"), "x")
    assert_equal %w[staging], RailsCredentialsWeb::Environment.all(APP_ROOT).map(&:name)
  end
end
