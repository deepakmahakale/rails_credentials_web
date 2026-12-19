require "test_helper"

class CheckTest < ActiveSupport::TestCase
  def run_check
    out = StringIO.new
    [RailsCredentialsWeb::Check.run(out), out.string]
  end

  test "passes with nothing flagged and nothing pending" do
    ok, output = run_check
    assert ok
    assert_equal "Credentials check passed.\n", output
  end

  test "fails on Rotate now, lists Rotate soon without failing, and skips ignored keys" do
    write_metadata("stale_after_days" => { "ignore" => ["secret_key_base"] },
                   "default" => { "stripe.key" => { "updated_at" => days_ago(400) }, "aws.key" => { "updated_at" => days_ago(200) },
                                  "secret_key_base" => { "updated_at" => days_ago(900) } })
    ok, output = run_check
    refute ok
    assert_match(/Rotate now \(changed over 365 days ago\):\n  default: stripe.key/, output)
    assert_match(/Rotate soon \(changed over 180 days ago\):\n  default: aws.key/, output)
    refute_includes output, "secret_key_base"

    write_metadata("default" => { "aws.key" => { "updated_at" => days_ago(200) } })
    ok, = run_check
    assert ok, "Rotate soon alone doesn't fail the check"
  end

  test "fails while a change request is pending, not after it's decided" do
    write_credentials("a: 1\n")
    request = RailsCredentialsWeb::ChangeRequest.propose(environment, [{ op: "delete", key: "a" }], title: "Drop a", by: "Priya")
    ok, output = run_check
    refute ok
    assert_match(/Pending change requests:\n  default: Drop a by Priya \(config\/credentials_requests\//, output)

    request.reject!(by: "Marcus", note: nil, activity: RailsCredentialsWeb::Activity.new(APP_ROOT.join("config/credentials_activity.jsonl")))
    assert run_check.first
  end

  test "needs no key: it reads only the metadata and request files" do
    write_metadata("default" => { "stripe.key" => { "updated_at" => days_ago(1) } })
    refute APP_ROOT.join("config/master.key").exist?
    assert run_check.first
  end
end
