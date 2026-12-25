require "test_helper"

class ActivityTest < ActiveSupport::TestCase
  def log = RailsCredentialsWeb::Activity.new(APP_ROOT.join("config/credentials_activity.jsonl"))
  def file = APP_ROOT.join("config/credentials_activity.jsonl")

  test "records one JSON line per event, without nil fields" do
    log.record("default", :added, key: "stripe.key", by: "Priya", type: "string")
    line = JSON.parse(file.read.lines.last)
    assert_equal %w[at env event key by type], line.keys
    assert_equal ["default", "added", "stripe.key", "Priya", "string"], line.values_at("env", "event", "key", "by", "type")
  end

  test "entries are newest first and can be narrowed by file, key and person" do
    file.write([
      { at: "2026-12-01T10:00:00Z", env: "default", event: "added", key: "a", by: "Priya" },
      { at: "2026-12-03T10:00:00Z", env: "default", event: "updated", key: "a", by: "Marcus" },
      { at: "2026-12-02T10:00:00Z", env: "production", event: "added", key: "a", by: "Priya" },
      { at: "2026-12-04T10:00:00Z", env: "default", event: "synced", by: "Elena", keys: %w[a b] }
    ].map { |e| JSON.generate(e) }.join("\n") + "\n")

    assert_equal %w[synced updated added added], log.entries.map { |e| e["event"] }
    assert_equal %w[2026-12-04 2026-12-03 2026-12-01], log.entries(env: "default").map { |e| e["at"][0, 10] }
    assert_equal %w[Marcus], log.entries(env: "default", key: "a", by: "Marcus").map { |e| e["by"] }
    assert_equal %w[synced], log.entries(key: "b").map { |e| e["event"] }, "a synced key counts as that key's history"
  end

  test "lines from two branches merged with merge=union all show, in time order" do
    ours   = JSON.generate(at: "2026-12-05T09:00:00Z", env: "default", event: "added", key: "ours", by: "Priya")
    theirs = JSON.generate(at: "2026-12-05T08:00:00Z", env: "default", event: "added", key: "theirs", by: "Marcus")
    file.write("#{ours}\n#{theirs}\n") # union merge keeps both, in no particular order
    assert_equal %w[ours theirs], log.entries.map { |e| e["key"] }
  end

  test "lines that aren't JSON objects are skipped, not fatal" do
    file.write(%({"at":"2026-12-01T10:00:00Z","event":"added","env":"default","key":"a"}\nnot json\n[1,2]\n{"no":"time"}\n))
    assert_equal %w[a], log.entries.map { |e| e["key"] }
  end

  test "no file means no entries" do
    assert_equal [], log.entries
  end
end
