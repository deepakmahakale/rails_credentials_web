require "tmpdir"
def run(name, yaml, key, value)
  Dir.mktmpdir do |d|
    keyp = File.join(d, "t.key"); File.write(keyp, ActiveSupport::EncryptedConfiguration.generate_key)
    encp = File.join(d, "t.yml.enc")
    ActiveSupport::EncryptedConfiguration.new(config_path: encp, key_path: keyp, env_key: "NOPE", raise_if_missing_key: true).write(yaml)
    env = RailsCredentialsWeb::Environment.new("t", encp, keyp)
    rewritten = env.add(key, value)
    out = ActiveSupport::EncryptedConfiguration.new(config_path: encp, key_path: keyp, env_key: "NOPE", raise_if_missing_key: true).read
    puts "== #{name}  (rewritten=#{rewritten})"; puts out
  rescue => e
    puts "== #{name}  ERROR #{e.class}: #{e.message}"
  end
end
base = "# top comment\nsecret_key_base: abc\naws:\n  # creds for s3\n  access_key_id: AK\n  secret_access_key: SK\n\n# stripe stuff\nstripe:\n  live:\n    key: sk_live\n  test:\n    key: sk_test # inline\nprivate_key: |\n  -----BEGIN-----\n  xyz\n  -----END-----\n"
run "nested one level", base, "aws.region", "ap-south-1"
run "nested two levels", base, "stripe.live.webhook", "whsec"
run "new branch under existing", base, "stripe.connect.client_id", "ca_1"
run "top-level after block scalar", base, "new_top", "v"
run "multiline value nested", base, "aws.cert", "line1\nline2\n"
run "4-space indent", "aws:\n    a: 1\n    b: 2\nz: 3\n", "aws.c", 3
run "flow style fallback", "aws: {a: 1}\n# keep?\n", "aws.b", 2
run "empty parent hash", "aws: {}\n", "aws.b", 2
run "empty file", "", "first", "x"
run "comments only", "# aws:\n#   key: 1\n", "first", "x"
run "symbol keys", ":aws:\n  :a: 1\n", "aws.b", 2
run "no trailing newline", "a: 1\nb:\n  c: 2", "b.d", true
run "number-looking string", "a: 1\n", "zip", "00123"
