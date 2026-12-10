require "test_helper"

class SecretsControllerTest < ActionDispatch::IntegrationTest
  SHARED = "# keep me\nsecret_key_base: base123\naws:\n  access_key: AKIA123\nhosts:\n  - a\n"

  setup { write_credentials(SHARED) }

  def row(key)
    css_select(%(.cs-row[data-key="#{key}"])).first
  end

  def form_token(selector)
    css_select("#{selector} input[name=authenticity_token]").first["value"]
  end

  # CSRF checks as in a real app, including per-form tokens (on in every app since load_defaults 5.0).
  def with_forgery_protection
    previous = [ActionController::Base.allow_forgery_protection, ActionController::Base.per_form_csrf_tokens]
    ActionController::Base.allow_forgery_protection = true
    ActionController::Base.per_form_csrf_tokens = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection, ActionController::Base.per_form_csrf_tokens = previous
  end

  # --- access --------------------------------------------------------------------

  test "the default rule only allows development" do
    controller = Struct.new(:request).new(Struct.new(:local?).new(true))
    refute RailsCredentialsWeb::Configuration.new.authorize.call(controller) # Rails.env is test here
  end

  test "non-local requests are refused" do
    get "/credentials", env: { "REMOTE_ADDR" => "8.8.8.8" }
    assert_response :forbidden
    refute_includes response.body, "AKIA123"
  end

  # --- listing and revealing --------------------------------------------------------

  test "lists every file as a tab and never puts values in the page" do
    write_credentials("db: x\n", "production")
    get "/credentials"
    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_select ".cs-tab", text: /shared/
    assert_select ".cs-tab", text: /production/
    assert_select ".cs-row", 3
    refute_includes response.body, "AKIA123"
    refute_includes response.body, "base123"
  end

  test "reveal returns one value, uncached" do
    get "/credentials/default/reveal", params: { key: "aws.access_key" }
    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_equal({ "key" => "aws.access_key", "value" => "AKIA123" }, response.parsed_body)

    get "/credentials/default/reveal", params: { key: "aws.nope" }
    assert_response :not_found
  end

  test "a file without its key shows why instead of failing" do
    write_credentials("a: 1\n", "production")
    APP_ROOT.join("config/credentials/production.key").delete
    get "/credentials/production"
    assert_response :success
    assert_select ".cs-empty", text: /No key found/
  end

  test "notes show as text under the value, escaped" do
    write_metadata("default" => { "aws.access_key" => { "note" => "<b>rotate</b> yearly" } })
    get "/credentials"
    assert_select %(.cs-row[data-key="aws.access_key"] .cs-note), text: "<b>rotate</b> yearly"
    refute_includes response.body, "<b>rotate</b>"
  end

  test "lists of text get an edit button and a List label; other lists don't" do
    write_credentials(SHARED + "ports:\n  - 80\n")
    get "/credentials"
    assert_select %(.cs-row[data-key="aws.access_key"] [data-action="edit"]), 1
    assert_select %(.cs-row[data-key="hosts"] [data-action="edit"]), 1
    assert_select %(.cs-row[data-key="hosts"][data-type="list"] .cs-type), text: "List"
    assert_select %(.cs-row[data-key="ports"] [data-action="edit"]), 0
  end

  test "reveal shows a list one item per line" do
    write_credentials("domains:\n  - a.com\n  - b.com\n")
    get "/credentials/default/reveal", params: { key: "domains" }
    assert_equal "a.com\nb.com", response.parsed_body["value"]
  end

  test "add and edit a list from one-item-per-line input" do
    post "/credentials/default", params: { secret: { key: "domains", type: "list", value: "a.com\r\nb.com\r\n" } }
    assert_redirected_to "/credentials/default?added=domains"
    assert_includes read_credentials, "domains:\n  - a.com\n  - b.com\n"

    patch "/credentials/default", params: { secret: { key: "hosts", type: "list", value: "a\nb\n" } }
    assert_redirected_to "/credentials/default?changed=hosts"
    assert_includes read_credentials, "hosts:\n  - a\n  - b\n"
    assert_equal "list", read_metadata.dig("default", "hosts", "type")
  end

  test "saving a list unchanged doesn't touch the file" do
    patch "/credentials/default", params: { secret: { key: "hosts", type: "list", value: "a" } }
    follow_redirect!
    assert_select ".cs-flash", text: /value didn't change/
    assert_equal SHARED, read_credentials
  end

  # --- adding ------------------------------------------------------------------------

  test "add writes the secret, keeps comments and records metadata" do
    post "/credentials/default", params: { secret: { key: "stripe.key", type: "string", value: "sk_1", note: "live" } }
    assert_redirected_to "/credentials/default?added=stripe.key"
    assert_includes read_credentials, "# keep me\n"
    assert_includes read_credentials, "stripe:\n  key: sk_1\n"
    assert_equal ["string", "live", "Tester"], read_metadata.dig("default", "stripe.key").values_at("type", "note", "updated_by")
  end

  test "add shows the problem and keeps the form filled in" do
    post "/credentials/default", params: { secret: { key: "aws.access_key", type: "string", value: "x" } }
    assert_response :unprocessable_entity
    assert_select ".cs-form-error", text: /already exists/
    assert_select "#cs-add.is-open[data-mode=add]"
    assert_equal SHARED, read_credentials
  end

  # --- editing -----------------------------------------------------------------------

  test "edit changes the value and starts tracking" do
    patch "/credentials/default", params: { secret: { key: "aws.access_key", type: "string", value: "AKIA999", note: "" } }
    assert_redirected_to "/credentials/default?changed=aws.access_key"
    assert_equal SHARED.sub("AKIA123", "AKIA999"), read_credentials
    assert read_metadata.dig("default", "aws.access_key", "updated_at")
  end

  test "a note-only edit leaves the file and the last-changed date alone" do
    old = days_ago(400)
    write_metadata("default" => { "aws.access_key" => { "type" => "string", "updated_at" => old } })
    patch "/credentials/default", params: { secret: { key: "aws.access_key", type: "string", value: "AKIA123", note: "prod" } }
    follow_redirect!
    assert_select ".cs-flash", text: /value didn't change/
    assert_equal SHARED, read_credentials
    assert_equal [old, "prod"], read_metadata.dig("default", "aws.access_key").values_at("updated_at", "note")
  end

  test "a type change with the same text still counts as a value change" do
    write_credentials("port: \"80\"\n")
    patch "/credentials/default", params: { secret: { key: "port", type: "number", value: "80" } }
    assert_equal 80, YAML.load(read_credentials)["port"]
  end

  test "edit errors reopen the form in edit mode" do
    patch "/credentials/default", params: { secret: { key: "aws.access_key", type: "number", value: "abc" } }
    assert_response :unprocessable_entity
    assert_select "#cs-add.is-open[data-mode=edit]"
    assert_select "#cs-method[value=patch]"
    assert_select "#secret_key[readonly]"
    assert_select ".cs-form-error", text: /must be a number/

    write_credentials(SHARED + "ports:\n  - 80\n")
    patch "/credentials/default", params: { secret: { key: "ports", type: "list", value: "81" } }
    assert_response :unprocessable_entity
    assert_select ".cs-form-error", text: /non-text items/
    assert_equal SHARED + "ports:\n  - 80\n", read_credentials
  end

  test "editing a key that was removed meanwhile redirects with an alert" do
    patch "/credentials/default", params: { secret: { key: "gone", type: "string", value: "x" } }
    follow_redirect!
    assert_select ".cs-flash--alert", text: /no longer exists/
  end

  test "the add/edit form's CSRF token works for both POST and PATCH" do
    with_forgery_protection do
      get "/credentials"
      post "/credentials/default", params: { authenticity_token: form_token("#cs-add-form"), secret: { key: "new_key", type: "string", value: "v" } }
      assert_response :redirect

      get "/credentials"
      patch "/credentials/default", params: { authenticity_token: form_token("#cs-add-form"), secret: { key: "new_key", type: "string", value: "v2" } }
      assert_response :redirect
      assert_equal "v2", YAML.load(read_credentials)["new_key"]
    end
  end

  # --- sync --------------------------------------------------------------------------

  test "sync button counts untracked secrets and disappears once they're tracked" do
    write_metadata("default" => { "aws.access_key" => { "updated_at" => days_ago(1) } })
    with_forgery_protection do
      get "/credentials"
      assert_select "form[action='/credentials/default/sync'] .cs-count-pill", text: "2"
      post "/credentials/default/sync", params: { authenticity_token: form_token("form[action='/credentials/default/sync']") }
    end
    follow_redirect!
    assert_select ".cs-flash", text: /Now tracking 2 secrets/
    assert_select "form[action='/credentials/default/sync']", 0
    assert_select %(.cs-row[data-key="hosts"] .cs-age), text: /tracked/
    assert read_metadata.dig("default", "secret_key_base", "synced_at")
    assert_equal SHARED, read_credentials
  end

  # --- staleness -----------------------------------------------------------------------

  test "rows past the thresholds are highlighted, ignored keys are not" do
    write_credentials("fresh: a\nsix_months: b\nyear_plus: c\nsecret_key_base: d\nuntracked: e\n")
    write_metadata("default" => {
      "fresh" => { "updated_at" => days_ago(100) },
      "six_months" => { "updated_at" => days_ago(200) },
      "year_plus" => { "updated_at" => days_ago(400) },
      "secret_key_base" => { "updated_at" => days_ago(900) }
    })
    get "/credentials"
    assert_equal "cs-row", row("fresh")["class"]
    assert_equal "cs-row cs-row--warning", row("six_months")["class"]
    assert_equal "cs-row cs-row--error", row("year_plus")["class"]
    assert_equal "cs-row", row("secret_key_base")["class"]
    assert_equal "cs-row", row("untracked")["class"]
    assert_select %(.cs-row[data-key="six_months"] .cs-badge--warning), text: "Rotate soon"
    assert_select %(.cs-row[data-key="year_plus"] .cs-badge--error), text: "Rotate now"
  end

  test "thresholds and the ignore list come from credentials_meta.yml" do
    write_credentials("fresh: a\nsecret_key_base: d\n")
    write_metadata("stale_after_days" => { "warning" => 30, "error" => 60, "ignore" => [] },
                   "default" => { "fresh" => { "updated_at" => days_ago(45) }, "secret_key_base" => { "updated_at" => days_ago(90) } })
    get "/credentials"
    assert_equal "cs-row cs-row--warning", row("fresh")["class"]
    assert_equal "cs-row cs-row--error", row("secret_key_base")["class"]
    assert_select %(.cs-row[data-key="fresh"] .cs-badge[title*="30 days"])
  end

  test "invalid settings fail loudly instead of being ignored" do
    write_metadata("stale_after_days" => { "warning" => "soon" })
    error = assert_raises(RailsCredentialsWeb::Error) { get "/credentials" }
    assert_match(/stale_after_days.warning/, error.message)
  end
end
