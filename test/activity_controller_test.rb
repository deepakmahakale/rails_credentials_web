require "test_helper"

class ActivityControllerTest < ActionDispatch::IntegrationTest
  SHARED = "aws:\n  access_key: AKIA123OLD\n  region: eu-west-1\nhosts:\n  - a\n"

  setup { write_credentials(SHARED) }

  def entries = RailsCredentialsWeb::Activity.new(APP_ROOT.join("config/credentials_activity.jsonl")).entries
  def log_text = APP_ROOT.join("config/credentials_activity.jsonl").then { |f| f.exist? ? f.read : "" }

  def save(key, value, type: "string", note: "")
    patch "/credentials/default", params: { secret: { key: key, type: type, value: value, note: note } }
  end

  # --- what gets logged -------------------------------------------------------------

  test "add, rotate, note-only edit, sync and delete each log one event, and never a value" do
    post "/credentials/default", params: { secret: { key: "stripe.key", type: "string", value: "sk_live_NEWVALUE", note: "" } }
    write_metadata("default" => { "stripe.key" => { "type" => "string", "updated_at" => days_ago(400) } }) # make it overdue
    save "stripe.key", "sk_live_ROTATED"
    save "stripe.key", "sk_live_ROTATED", note: "Live key"
    save "stripe.key", "sk_live_ROTATED", note: "Live key" # nothing changed: nothing logged
    post "/credentials/default/sync"
    delete "/credentials/default", params: { key: "stripe.key" }

    events = entries.reverse
    assert_equal %w[added updated edited synced deleted], events.map { |e| e["event"] }
    assert_equal "error", events[1]["stale"], "a value change on an overdue key is logged as a rotation"
    assert_equal %w[note], events[2]["changed"]
    assert_equal %w[aws.access_key aws.region hosts], events[3]["keys"]
    assert events.all? { |e| e["by"] == "Tester" && e["env"] == "default" }
    refute_match(/sk_live|AKIA/, log_text, "the log must never contain values")
  end

  # --- deleting ------------------------------------------------------------------------

  test "delete removes the secret and its metadata, keeps its history, with CSRF on" do
    write_metadata("default" => { "aws.region" => { "type" => "string", "updated_at" => days_ago(3) } })
    with_forgery_protection do
      get "/credentials"
      token = css_select(%(form.cs-delete input[name="key"][value="aws.region"])).first.parent.at_css("input[name=authenticity_token]")["value"]
      delete "/credentials/default", params: { key: "aws.region", authenticity_token: token }
    end
    follow_redirect!
    assert_select ".cs-flash", text: /Deleted aws.region from config\/credentials.yml.enc/
    assert_equal "aws:\n  access_key: AKIA123OLD\nhosts:\n  - a\n", read_credentials
    assert_nil read_metadata.dig("default", "aws.region")
    assert_equal %w[deleted], entries.map { |e| e["event"] }
  end

  test "deleting a group or a missing key explains instead of failing" do
    delete "/credentials/default", params: { key: "aws" }
    follow_redirect!
    assert_select ".cs-flash--alert", text: /group of keys/
    delete "/credentials/default", params: { key: "nope" }
    follow_redirect!
    assert_select ".cs-flash--alert", text: /no longer exists/
    assert_equal SHARED, read_credentials
  end

  # --- the page ----------------------------------------------------------------------------

  test "the activity page shows the timeline in plain sentences" do
    APP_ROOT.join("config/credentials_activity.jsonl").write([
      { at: "2026-11-30T09:00:00Z", env: "default", event: "added", key: "stripe.key", by: "Priya" },
      { at: "2026-12-01T09:00:00Z", env: "default", event: "updated", key: "stripe.key", by: "Marcus", stale: "error" },
      { at: "2026-12-01T10:00:00Z", env: "default", event: "edited", key: "stripe.key", by: "Marcus", changed: %w[note] },
      { at: "2026-12-02T09:00:00Z", env: "default", event: "synced", by: "Elena", keys: %w[aws.region hosts] },
      { at: "2026-12-03T09:00:00Z", env: "default", event: "deleted", key: "old.token", by: "Priya" },
      { at: "2026-12-03T09:30:00Z", env: "production", event: "added", key: "prod.only", by: "Priya" }
    ].map { |e| JSON.generate(e) }.join("\n") + "\n")

    get "/credentials/default/activity"
    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
    texts = css_select(".cs-log-text").map { |n| n.text.squish }
    assert_equal ["Priya deleted old.token", "Elena started tracking 2 secrets: aws.region, hosts",
                  "Marcus changed the note of stripe.key", "Marcus rotated stripe.key was Rotate now", "Priya added stripe.key"], texts
    refute_includes response.body, "prod.only", "each file has its own timeline"
    assert_select ".cs-subnav-link.is-active", text: "Activity"
    assert_select %(.cs-tab[href="/credentials/default/activity"])
  end

  test "filter by key or person from the links, and clear the filter" do
    APP_ROOT.join("config/credentials_activity.jsonl").write([
      { at: "2026-12-01T09:00:00Z", env: "default", event: "added", key: "a", by: "Priya" },
      { at: "2026-12-02T09:00:00Z", env: "default", event: "added", key: "b", by: "Marcus" }
    ].map { |e| JSON.generate(e) }.join("\n") + "\n")

    get "/credentials/default/activity", params: { key: "a" }
    assert_equal ["Priya added a"], css_select(".cs-log-text").map { |n| n.text.squish }
    assert_select ".cs-chip[href='/credentials/default/activity']", text: /key\s+a/

    get "/credentials/default/activity", params: { by: "Marcus" }
    assert_equal ["Marcus added b"], css_select(".cs-log-text").map { |n| n.text.squish }

    get "/credentials/default/activity", params: { key: "nothing" }
    assert_select ".cs-empty h2", text: "Nothing matches these filters"
  end

  test "names and keys from the log are escaped" do
    APP_ROOT.join("config/credentials_activity.jsonl").write(JSON.generate(at: "2026-12-01T09:00:00Z", env: "default", event: "added", key: "a", by: "<img src=x onerror=alert(1)>") + "\n")
    get "/credentials/default/activity"
    refute_includes response.body, "<img src=x"
  end

  test "an empty log explains where history will be kept" do
    get "/credentials/default/activity"
    assert_select ".cs-empty", text: /config\/credentials_activity.jsonl/
  end

  test "each secret links to its own history" do
    get "/credentials"
    assert_select %(.cs-row[data-key="aws.region"] a[href="/credentials/default/activity?key=aws.region"])
  end

  def with_forgery_protection
    previous = [ActionController::Base.allow_forgery_protection, ActionController::Base.per_form_csrf_tokens]
    ActionController::Base.allow_forgery_protection = true
    ActionController::Base.per_form_csrf_tokens = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection, ActionController::Base.per_form_csrf_tokens = previous
  end
end
