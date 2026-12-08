require "tmpdir"
def run(name, yaml, key, value)
  Dir.mktmpdir do |d|
    keyp = File.join(d, "t.key"); File.write(keyp, ActiveSupport::EncryptedConfiguration.generate_key)
    encp = File.join(d, "t.yml.enc")
    ActiveSupport::EncryptedConfiguration.new(config_path: encp, key_path: keyp, env_key: "NOPE", raise_if_missing_key: true).write(yaml)
    env = RailsCredentialsWeb::Environment.new("t", encp, keyp)
    rewritten = env.update(key, value)
    out = ActiveSupport::EncryptedConfiguration.new(config_path: encp, key_path: keyp, env_key: "NOPE", raise_if_missing_key: true).read
    puts "== #{name}  (rewritten=#{rewritten})"; puts out
  rescue => e
    puts "== #{name}  ERROR #{e.class}: #{e.message}"
  end
end
base = "# top comment\nsecret_key_base: abc\naws:\n  # creds for s3\n  access_key_id: AK\n  secret_access_key: SK\n\n# stripe stuff\nstripe:\n  live:\n    key: sk_live\n  test:\n    key: sk_test # inline\nprivate_key: |\n  -----BEGIN-----\n  xyz\n  -----END-----\n\n# trailing comment\nlast: 1\n"
run "top-level", base, "secret_key_base", "def"
run "nested one level", base, "aws.access_key_id", "AK2"
run "nested two levels", base, "stripe.live.key", "sk_live_2"
run "same leaf name elsewhere", base, "stripe.test.key", "sk_test_2"
run "block scalar to block scalar", base, "private_key", "-----BEGIN-----\nnew\n-----END-----\n"
run "single line to multiline", base, "aws.secret_access_key", "line1\nline2\n"
run "string to number", base, "last", 2
run "value on next line", "a:\n  b:\n    long\n    folded\nc: 1\n", "a.b", "short"
run "4-space indent", "aws:\n    a: 1\n    b: 2\nz: 3\n", "aws.b", 20
run "flow style fallback", "aws: {a: 1, b: 2}\n# keep?\n", "aws.b", 3
run "symbol keys", ":aws:\n  :a: 1\n", "aws.a", 2
run "quoted key", "\"weird\": x\n", "weird", "y"
run "anchor used elsewhere", "a: &x 1\nb: *x\n", "a", 2
run "no trailing newline", "a: 1\nb:\n  c: 2", "b.c", 3
run "missing key", base, "aws.nope", "x"
run "group, not a value", base, "aws", "x"
run "list value", "hosts:\n  - a\n  - b\n", "hosts", "c"
run "inline comment kept", "a: 1 # rotate monthly\nb: 2\n", "a", 5
run "hash in quoted value", "a: \"x # y\" # note\n", "a", "z"
run "inline comment, multiline new value", "a: x # note\n", "a", "l1\nl2\n"
run "yes-like key", "y: 1\n", "y", 2
