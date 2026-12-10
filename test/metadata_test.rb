require "test_helper"

class MetadataTest < ActiveSupport::TestCase
  def secret(key, meta = {})
    RailsCredentialsWeb::Secret.new(key: key, value: "x", meta: meta)
  end

  # --- stale_after_days settings -----------------------------------------------

  test "defaults when the file or section is missing" do
    assert_equal({ "warning" => 180, "error" => 365, "ignore" => ["secret_key_base"] }, metadata.stale_after_days)
  end

  test "reads custom thresholds and fills in missing ones" do
    write_metadata("stale_after_days" => { "error" => 500, "ignore" => ["aws.*"] })
    assert_equal({ "warning" => 180, "error" => 500, "ignore" => ["aws.*"] }, metadata.stale_after_days)
  end

  test "a bare ignore: means nothing is ignored" do
    File.write(APP_ROOT.join("config/credentials_meta.yml"), "stale_after_days:\n  ignore:\n")
    assert_equal [], metadata.stale_after_days["ignore"]
  end

  test "rejects bad settings with a message naming the setting" do
    write_metadata("stale_after_days" => { "warning" => "6 months" })
    assert_match(/stale_after_days.warning .* whole number of days/, assert_raises(RailsCredentialsWeb::Error) { metadata.stale_after_days }.message)

    write_metadata("stale_after_days" => { "error" => 0 })
    assert_raises(RailsCredentialsWeb::Error) { metadata.stale_after_days }

    write_metadata("stale_after_days" => { "ignore" => "secret_key_base" })
    assert_match(/ignore .* must be a list/, assert_raises(RailsCredentialsWeb::Error) { metadata.stale_after_days }.message)
  end

  # --- writing -------------------------------------------------------------------

  test "saving writes the header, the settings first and the files sorted" do
    write_metadata("stale_after_days" => { "error" => 400 }, "production" => {}, "default" => {})
    metadata.record_created("production", "b", type: "string", note: nil, by: "Tester")
    metadata.record_created("default", "a", type: "string", note: nil, by: "Tester")

    text = APP_ROOT.join("config/credentials_meta.yml").read
    assert text.start_with?("# Managed by rails_credentials_web.")
    assert_equal %w[stale_after_days default production], read_metadata.keys
    assert_equal({ "warning" => 180, "error" => 400, "ignore" => ["secret_key_base"] }, read_metadata["stale_after_days"])
  end

  test "record_created stores type, note, times and author, never the value" do
    metadata.record_created("default", "stripe.key", type: "string", note: "live key", by: "Tester")
    entry = read_metadata.dig("default", "stripe.key")
    assert_equal %w[type note created_at updated_at updated_by], entry.keys
    assert_equal ["string", "live key", "Tester"], entry.values_at("type", "note", "updated_by")
  end

  test "a value change moves updated_at and clears synced_at" do
    write_metadata("default" => { "k" => { "type" => "string", "created_at" => days_ago(400), "updated_at" => days_ago(400),
                                           "updated_by" => "Old", "synced_at" => days_ago(400) } })
    metadata.record_updated("default", "k", type: "string", note: "", by: "Tester", value_changed: true)
    entry = read_metadata.dig("default", "k")
    assert_in_delta Time.now, Time.iso8601(entry["updated_at"]), 5
    assert_equal "Tester", entry["updated_by"]
    assert_equal days_ago(400)[0, 10], entry["created_at"][0, 10]
    refute entry.key?("synced_at")
  end

  test "a type- or note-only change keeps updated_at, so staleness isn't reset" do
    old = days_ago(400)
    write_metadata("default" => { "k" => { "type" => "string", "created_at" => old, "updated_at" => old, "updated_by" => "Old" } })
    metadata.record_updated("default", "k", type: "url", note: " rotate yearly ", by: "Tester", value_changed: false)
    entry = read_metadata.dig("default", "k")
    assert_equal [old, "Old", "url", "rotate yearly"], entry.values_at("updated_at", "updated_by", "type", "note")
  end

  test "a note-only change starts tracking an untracked secret" do
    metadata.record_updated("default", "k", type: "string", note: "", by: "Tester", value_changed: false)
    assert read_metadata.dig("default", "k", "updated_at")
  end

  test "sync tracks only untracked secrets and marks them synced" do
    old = days_ago(50)
    write_metadata("default" => { "tracked" => { "type" => "string", "updated_at" => old }, "noted" => { "note" => "keep me" } })
    secrets = [secret("tracked", "updated_at" => old), secret("noted", "note" => "keep me"), secret("new")]

    assert_equal %w[noted new], metadata.sync("default", secrets, by: "Tester")
    data = read_metadata["default"]
    assert_equal old, data["tracked"]["updated_at"]
    assert_equal "keep me", data["noted"]["note"]
    assert_equal "string", data["new"]["type"]
    assert data["new"]["synced_at"]
    assert_equal data["new"]["synced_at"], data["new"]["updated_at"]
  end

  test "sync with nothing to do doesn't create the file" do
    assert_equal [], metadata.sync("default", [secret("a", "updated_at" => days_ago(1))], by: "Tester")
    refute APP_ROOT.join("config/credentials_meta.yml").exist?
  end
end
