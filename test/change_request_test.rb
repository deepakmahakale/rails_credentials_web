require "test_helper"

class ChangeRequestTest < ActiveSupport::TestCase
  YAML_SRC = "# shared\nstripe:\n  key: sk_live_OLD\nmailgun: mg_OLD\n"
  CR = RailsCredentialsWeb::ChangeRequest

  setup { write_credentials(YAML_SRC) }

  def activity = RailsCredentialsWeb::Activity.new(APP_ROOT.join("config/credentials_activity.jsonl"))

  def propose(changes, title: "Rotate Stripe", by: "Priya")
    CR.propose(environment, changes, title: title, by: by)
  end

  def approve(request, by: "Marcus", **options)
    request.approve!(environment, by: by, metadata: metadata, activity: activity, **options)
  end

  # --- proposing ---------------------------------------------------------------------

  test "a proposal is readable YAML with the values sealed, and the credentials untouched" do
    request = propose([{ op: "add", key: "sendgrid.key", type: "string", note: "email", value: "SG.NEWVALUE" },
                       { op: "update", key: "stripe.key", type: "string", note: "", value: "sk_live_NEW" },
                       { op: "delete", key: "mailgun" }])
    text = request.path.read
    assert_match(/\A# A change request/, text)
    data = YAML.safe_load(text)
    assert_equal %w[default Rotate\ Stripe Priya pending], data.values_at("env", "title", "by", "status")
    assert_equal [%w[add sendgrid.key], %w[update stripe.key], %w[delete mailgun]], data["changes"].map { |c| c.values_at("op", "key") }
    refute_match(/SG\.NEWVALUE|sk_live_NEW|sk_live_OLD/, text, "values must never be readable in the request file")
    assert_equal({ "sendgrid.key" => "SG.NEWVALUE", "stripe.key" => "sk_live_NEW" }, request.values(environment))
    assert_match(/\A\d{8}-\d{6}-rotate-stripe\z/, request.id)
    assert_equal YAML_SRC, read_credentials
  end

  test "an invalid change is refused before anything is saved" do
    assert_raises(RailsCredentialsWeb::InvalidSecret) { propose([{ op: "add", key: "stripe.key", value: "x" }]) }
    assert_raises(RailsCredentialsWeb::InvalidSecret) { propose([{ op: "delete", key: "nope" }]) }
    assert_equal [], CR.all
  end

  test "two proposals in the same second get different files" do
    a = propose([{ op: "delete", key: "mailgun" }], title: "Same")
    b = propose([{ op: "delete", key: "mailgun" }], title: "Same")
    refute_equal a.id, b.id
    assert_equal 2, CR.all("default").size
  end

  # --- approving -----------------------------------------------------------------------

  test "approving applies every change, records author and approver, and drops the sealed values" do
    write_metadata("default" => { "stripe.key" => { "type" => "string", "updated_at" => days_ago(400) } })
    request = propose([{ op: "add", key: "sendgrid.key", type: "string", note: "email", value: "SG.NEWVALUE" },
                       { op: "update", key: "stripe.key", type: "string", note: "", value: "sk_live_NEW" },
                       { op: "delete", key: "mailgun" }])
    approve(request)

    assert_equal({ "stripe" => { "key" => "sk_live_NEW" }, "sendgrid" => { "key" => "SG.NEWVALUE" } }, YAML.load(read_credentials))
    assert_includes read_credentials, "# shared\n", "comments are kept, as with any edit"
    assert_equal %w[Priya Marcus], read_metadata.dig("default", "stripe.key").values_at("updated_by", "approved_by")
    assert_equal %w[Priya Marcus email], read_metadata.dig("default", "sendgrid.key").values_at("updated_by", "approved_by", "note")

    events = activity.entries.reverse.map { |e| e.values_at("event", "key", "by", "approved_by", "request") }
    assert_equal [["added", "sendgrid.key", "Priya", "Marcus", request.id], ["updated", "stripe.key", "Priya", "Marcus", request.id],
                  ["deleted", "mailgun", "Priya", "Marcus", request.id], ["approved", nil, "Marcus", nil, request.id]], events
    assert_equal "error", activity.entries.find { |e| e["event"] == "updated" }["stale"], "approving an overdue key is a rotation"

    saved = CR.find(request.id)
    assert_equal %w[applied Marcus], [saved.status, saved.reviewed_by]
    refute saved.data.key?("values")
    assert_raises(RailsCredentialsWeb::InvalidSecret) { approve(saved) }
  end

  test "you can't approve your own request" do
    request = propose([{ op: "delete", key: "mailgun" }], by: "Priya")
    error = assert_raises(RailsCredentialsWeb::InvalidSecret) { approve(request, by: "Priya") }
    assert_match(/someone else/, error.message)
    assert_equal YAML_SRC, read_credentials
  end

  test "a request is out of date once one of its own keys changes, and applies only when forced" do
    request = propose([{ op: "update", key: "stripe.key", type: "string", note: "", value: "sk_live_NEW" }])
    environment.update("stripe.key", "sk_live_SOMEONE_ELSE") # someone else's change to the same key lands first
    assert request.out_of_date?(environment)
    assert_raises(RailsCredentialsWeb::InvalidSecret) { approve(request) }
    approve(request, force: true)
    assert_equal "sk_live_NEW", YAML.load(read_credentials).dig("stripe", "key")
  end

  test "changes to other keys don't make a request out of date" do
    a = propose([{ op: "update", key: "stripe.key", type: "string", note: "", value: "sk_live_NEW" }], title: "A")
    b = propose([{ op: "add", key: "sendgrid.key", type: "string", value: "SG.NEW" }], title: "B")
    approve(a)
    refute b.out_of_date?(environment), "approving one request mustn't block the next"
    approve(b)
    assert_equal "SG.NEW", YAML.load(read_credentials).dig("sendgrid", "key")
  end

  test "the fingerprints in a request file reveal nothing about values" do
    request = propose([{ op: "update", key: "stripe.key", type: "string", note: "", value: "sk_live_NEW" }])
    plain = [Digest::SHA256.hexdigest("sk_live_OLD"), Digest::SHA256.hexdigest(JSON.generate(["value", "sk_live_OLD"]))]
    refute_includes plain, request.data["base"]["stripe.key"]
  end

  test "a change that no longer applies stops the whole request, before anything is written" do
    request = propose([{ op: "update", key: "stripe.key", type: "string", note: "", value: "sk_live_NEW" }, { op: "delete", key: "mailgun" }])
    environment.delete("mailgun")
    before = read_credentials
    error = assert_raises(RailsCredentialsWeb::InvalidSecret) { approve(request, force: true) }
    assert_match(/no longer exists/, error.message)
    assert_equal before, read_credentials
    assert CR.find(request.id).pending?
  end

  test "an update that keeps the value only changes the note, and keeps the rotation clock" do
    old = days_ago(50)
    write_metadata("default" => { "stripe.key" => { "type" => "string", "updated_at" => old, "updated_by" => "Elena" } })
    request = propose([{ op: "update", key: "stripe.key", type: "string", note: "live", value: "sk_live_OLD" }])
    approve(request)
    assert_equal YAML_SRC, read_credentials
    assert_equal [old, "Elena", "live"], read_metadata.dig("default", "stripe.key").values_at("updated_at", "updated_by", "note")
    assert_equal "edited", activity.entries.find { |e| e["key"] == "stripe.key" }["event"]
  end

  test "rejecting records who and why, and drops the sealed values" do
    request = propose([{ op: "delete", key: "mailgun" }])
    request.reject!(by: "Marcus", note: " Still used by billing ", activity: activity)
    saved = CR.find(request.id)
    assert_equal ["rejected", "Marcus", "Still used by billing"], [saved.status, saved.reviewed_by, saved.review_note]
    refute saved.data.key?("values")
    assert_equal ["rejected", "Still used by billing"], activity.entries.first.values_at("event", "reason")
    assert_equal YAML_SRC, read_credentials
  end

  # --- request files come from pull requests ---------------------------------------------

  test "request files are loaded safely and checked for shape" do
    dir = CR.dir.tap(&:mkpath)
    dir.join("evil.yml").write("--- !ruby/object:OpenStruct\ntable: {}\n")
    dir.join("shape.yml").write("changes:\n  - op: drop_database\n    key: x\n")
    dir.join("list.yml").write("- a\n- b\n")
    assert_equal [], CR.all
    assert_raises(KeyError) { CR.find("evil") }
    assert_raises(KeyError) { CR.find("../../credentials") }
  end

  test "reading a request file never makes Ruby load a class" do
    lazy = APP_ROOT.join("cr_lazy_probe.rb")
    lazy.write("$cr_lazy_probe_loaded = true\nclass ChangeRequestTest::LazyProbe; end\n")
    ChangeRequestTest.autoload(:LazyProbe, lazy.to_s)
    CR.dir.tap(&:mkpath).join("probe.yml").write("changes: !ruby/class ChangeRequestTest::LazyProbe\n")
    CR.all
    assert_nil $cr_lazy_probe_loaded
  end

  test "sealed values that were tampered with are refused" do
    request = propose([{ op: "add", key: "sendgrid.key", type: "string", value: "SG.NEWVALUE" }])
    request.data["values"] = request.data["values"].reverse
    request.save!
    error = assert_raises(RailsCredentialsWeb::InvalidSecret) { approve(CR.find(request.id)) }
    assert_match(/can't be read with this file's key/, error.message)
    assert_equal YAML_SRC, read_credentials
  end
end
