require "test_helper"

class SecretTest < ActiveSupport::TestCase
  DEFAULTS = { "warning" => 180, "error" => 365, "ignore" => ["secret_key_base"] }.freeze

  def secret(key = "stripe.key", value: "x", meta: {})
    RailsCredentialsWeb::Secret.new(key: key, value: value, meta: meta)
  end

  def changed(days_ago, key = "stripe.key")
    secret(key, meta: { "updated_at" => days_ago(days_ago) })
  end

  # --- staleness -------------------------------------------------------------

  test "fresh, warning and error levels" do
    assert_nil changed(10).staleness(DEFAULTS)
    assert_nil changed(179).staleness(DEFAULTS)
    assert_equal :warning, changed(181).staleness(DEFAULTS)
    assert_equal :warning, changed(364).staleness(DEFAULTS)
    assert_equal :error, changed(366).staleness(DEFAULTS)
  end

  test "custom thresholds" do
    settings = DEFAULTS.merge("warning" => 30, "error" => 60)
    assert_nil changed(29).staleness(settings)
    assert_equal :warning, changed(31).staleness(settings)
    assert_equal :error, changed(61).staleness(settings)
  end

  test "untracked secrets are never stale" do
    assert_nil secret.staleness(DEFAULTS)
  end

  test "ignored keys are never stale, with * matching across dots" do
    settings = DEFAULTS.merge("ignore" => ["secret_key_base", "active_record_encryption.*", "aws.*"])
    assert_nil changed(900, "secret_key_base").staleness(settings)
    assert_nil changed(900, "active_record_encryption.primary_key").staleness(settings)
    assert_nil changed(900, "aws.s3.key").staleness(settings)
    assert_equal :error, changed(900, "stripe.key").staleness(settings)
    assert_equal :error, changed(900, "secret_key_base_old").staleness(settings)
  end

  test "an empty ignore list flags everything" do
    assert_equal :error, changed(900, "secret_key_base").staleness(DEFAULTS.merge("ignore" => []))
  end

  # --- metadata-backed attributes -------------------------------------------

  test "tracked, synced and editable" do
    refute secret.tracked?
    assert changed(1).tracked?
    refute changed(1).synced?
    assert secret(meta: { "updated_at" => days_ago(1), "synced_at" => days_ago(1) }).synced?
    assert secret(value: "x").editable?
    refute secret(value: ["a"]).editable?
    refute secret(value: { "a" => 1 }).editable?
  end

  test "type comes from metadata, otherwise from the value" do
    assert_equal "url", secret(meta: { "type" => "url" }).type
    assert_equal "number", secret(value: 3).type
    assert_equal "boolean", secret(value: false).type
    assert_equal "multiline", secret(value: "a\nb").type
    assert_equal "url", secret(value: "postgres://u:p@h/db").type
    assert_equal "string", secret(value: "plain").type
    assert_equal "string", secret(value: "x", meta: { "type" => "bogus" }).type
  end

  test "display value" do
    assert_equal "", secret(value: nil).display_value
    assert_equal "3", secret(value: 3).display_value
    assert_equal %({\n  "a": 1\n}), secret(value: { "a" => 1 }).display_value
  end

  # --- form input ------------------------------------------------------------

  test "coerce turns form input into typed values" do
    coerce = RailsCredentialsWeb::Secret.method(:coerce)
    assert_equal "abc", coerce.("abc", "string")
    assert_equal "a\nb", coerce.("a\r\nb", "multiline")
    assert_equal "https://x.test", coerce.(" https://x.test ", "url")
    assert_equal 42, coerce.("42", "number")
    assert_equal(-1.5, coerce.("-1.5", "number"))
    assert_equal true, coerce.("true", "boolean")
    assert_equal false, coerce.("False", "boolean")
  end

  test "coerce rejects bad input" do
    coerce = RailsCredentialsWeb::Secret.method(:coerce)
    assert_raises(ArgumentError) { coerce.("", "string") }
    assert_raises(ArgumentError) { coerce.("  ", "multiline") }
    assert_raises(ArgumentError) { coerce.("not a url", "url") }
    assert_raises(ArgumentError) { coerce.("12abc", "number") }
    assert_raises(ArgumentError) { coerce.("yes", "boolean") }
    assert_raises(ArgumentError) { coerce.("x", "nope") }
  end
end
