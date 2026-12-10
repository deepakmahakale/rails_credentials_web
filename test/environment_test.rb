require "test_helper"

class EnvironmentTest < ActiveSupport::TestCase
  BASE = <<~YAML
    # top comment
    secret_key_base: abc
    aws:
      # creds for s3
      access_key_id: AK
      secret_access_key: SK

    # stripe stuff
    stripe:
      live:
        key: sk_live
      test:
        key: sk_test # inline
    private_key: |
      -----BEGIN-----
      xyz
      -----END-----
  YAML

  # Writes `yaml`, applies the change, and returns [new file text, rewritten?].
  def change(yaml, action, key, value)
    write_credentials(yaml)
    rewritten = environment.public_send(action, key, value)
    [read_credentials, rewritten]
  end

  # --- finding files -------------------------------------------------------

  test "lists the shared file first, then config/credentials/*.yml.enc by name" do
    write_credentials("a: 1\n")
    write_credentials("a: 1\n", "staging")
    write_credentials("a: 1\n", "production")
    envs = RailsCredentialsWeb::Environment.all(APP_ROOT)
    assert_equal %w[default production staging], envs.map(&:name)
    assert_equal %w[shared production staging], envs.map(&:label)
  end

  test "reports a locked file and a wrong key instead of raising" do
    write_credentials("a: 1\n", "production")
    APP_ROOT.join("config/credentials/production.key").delete
    assert environment("production").locked?
    assert_match(/No key found/, environment("production").problem)

    write_credentials("a: 1\n", "staging")
    APP_ROOT.join("config/credentials/staging.key").write(ActiveSupport::EncryptedConfiguration.generate_key)
    assert_match(/doesn't decrypt/, environment("staging").problem)
  end

  test "flattens nested keys to dotted paths" do
    write_credentials(BASE)
    keys = environment.secrets(metadata).map(&:key)
    assert_equal %w[secret_key_base aws.access_key_id aws.secret_access_key stripe.live.key stripe.test.key private_key], keys
  end

  # --- adding --------------------------------------------------------------

  test "add nests under an existing parent and keeps comments" do
    text, rewritten = change(BASE, :add, "aws.region", "ap-south-1")
    refute rewritten
    assert_includes text, "  secret_access_key: SK\n  region: ap-south-1\n\n# stripe stuff\n"
    assert_includes text, "# top comment\n"
    assert_includes text, "key: sk_test # inline\n"
  end

  test "add two levels deep" do
    text, = change(BASE, :add, "stripe.live.webhook", "whsec")
    assert_includes text, "  live:\n    key: sk_live\n    webhook: whsec\n  test:\n"
  end

  test "add creates a new branch under an existing parent" do
    text, = change(BASE, :add, "stripe.connect.client_id", "ca_1")
    assert_includes text, "    key: sk_test # inline\n  connect:\n    client_id: ca_1\nprivate_key: |\n"
  end

  test "add a top-level key after a block scalar" do
    text, = change(BASE, :add, "new_top", "v")
    assert text.end_with?("  -----END-----\nnew_top: v\n")
  end

  test "add a multiline value" do
    text, = change(BASE, :add, "aws.cert", "line1\nline2\n")
    assert_includes text, "  secret_access_key: SK\n  cert: |\n    line1\n    line2\n"
  end

  test "add respects 4-space indentation" do
    assert_equal "aws:\n    a: 1\n    b: 2\n    c: 3\nz: 3\n", change("aws:\n    a: 1\n    b: 2\nz: 3\n", :add, "aws.c", 3).first
  end

  test "add fills an empty parent hash" do
    assert_equal "aws:\n  b: 2\n", change("aws: {}\n", :add, "aws.b", 2).first
  end

  test "add to an empty file and to a comments-only file" do
    assert_equal "first: x\n", change("", :add, "first", "x").first
    assert_equal "# aws:\n#   key: 1\nfirst: x\n", change("# aws:\n#   key: 1\n", :add, "first", "x").first
  end

  test "add under symbol keys" do
    assert_equal ":aws:\n  :a: 1\n  b: 2\n", change(":aws:\n  :a: 1\n", :add, "aws.b", 2).first
  end

  test "add to a file without a trailing newline" do
    assert_equal "a: 1\nb:\n  c: 2\n  d: true\n", change("a: 1\nb:\n  c: 2", :add, "b.d", true).first
  end

  test "add keeps number-looking strings as strings" do
    text, = change("a: 1\n", :add, "zip", "00123")
    assert_equal "00123", YAML.load(text)["zip"]
  end

  test "add under an inline parent rewrites the whole file and says so" do
    text, rewritten = change("aws: {a: 1}\n# keep?\n", :add, "aws.b", 2)
    assert rewritten
    assert_equal "aws:\n  a: 1\n  b: 2\n", text
  end

  test "add refuses existing keys, bad names and nesting under a value" do
    write_credentials(BASE)
    env = environment
    assert_raises(RailsCredentialsWeb::Environment::InvalidSecret) { env.add("aws.access_key_id", "x") }
    assert_raises(RailsCredentialsWeb::Environment::InvalidSecret) { env.add("aws..x", "x") }
    assert_raises(RailsCredentialsWeb::Environment::InvalidSecret) { env.add("1abc", "x") }
    error = assert_raises(RailsCredentialsWeb::Environment::InvalidSecret) { env.add("secret_key_base.child", "x") }
    assert_match(/already holds a value/, error.message)
    assert_equal BASE, read_credentials
  end

  # --- updating ------------------------------------------------------------

  test "update changes only the edited line" do
    text, rewritten = change(BASE, :update, "aws.access_key_id", "AK2")
    refute rewritten
    assert_equal BASE.sub("access_key_id: AK\n", "access_key_id: AK2\n"), text
  end

  test "update a top-level key and a deeply nested key" do
    assert_equal BASE.sub("secret_key_base: abc", "secret_key_base: def"), change(BASE, :update, "secret_key_base", "def").first
    assert_equal BASE.sub("key: sk_live\n", "key: sk_live_2\n"), change(BASE, :update, "stripe.live.key", "sk_live_2").first
  end

  test "update picks the right key when the leaf name repeats and keeps its inline comment" do
    text, = change(BASE, :update, "stripe.test.key", "sk_test_2")
    assert_equal BASE.sub("key: sk_test # inline", "key: sk_test_2 # inline"), text
  end

  test "update replaces a whole block scalar" do
    text, = change(BASE, :update, "private_key", "-----BEGIN-----\nnew\n-----END-----\n")
    assert_equal BASE.sub("  xyz\n", "  new\n"), text
  end

  test "update turns a one-line value into a multiline one" do
    text, = change(BASE, :update, "aws.secret_access_key", "line1\nline2\n")
    assert_includes text, "  secret_access_key: |\n    line1\n    line2\n\n# stripe stuff\n"
  end

  test "update changes the type" do
    text, = change("a: x\nb: 1\n", :update, "a", 2)
    assert_equal "a: 2\nb: 1\n", text
    assert_equal 2, YAML.load(text)["a"]
  end

  test "update a value written on the next lines" do
    assert_equal "a:\n  b: short\nc: 1\n", change("a:\n  b:\n    long\n    folded\nc: 1\n", :update, "a.b", "short").first
  end

  test "update keeps the key exactly as written" do
    assert_equal ":aws:\n  :a: 2\n", change(":aws:\n  :a: 1\n", :update, "aws.a", 2).first
    assert_equal "\"weird\": \"y\"\n", change("\"weird\": x\n", :update, "weird", "y").first
    assert_equal "y: 2\n", change("y: 1\n", :update, "y", 2).first
  end

  test "update ignores a # inside a quoted value when keeping the comment" do
    assert_equal "a: z # note\n", change("a: \"x # y\" # note\n", :update, "a", "z").first
  end

  test "update with an anchor used elsewhere rewrites but keeps the other value" do
    text, = change("a: &x 1\nb: *x\n", :update, "a", 2)
    assert_equal({ "a" => 2, "b" => 1 }, YAML.load(text))
  end

  test "update under an inline parent rewrites the whole file and says so" do
    text, rewritten = change("aws: {a: 1, b: 2}\n# keep?\n", :update, "aws.b", 3)
    assert rewritten
    assert_equal "aws:\n  a: 1\n  b: 3\n", text
  end

  test "update refuses missing keys, groups and lists without touching the file" do
    write_credentials(BASE + "hosts:\n  - a\n")
    env = environment
    assert_raises(KeyError) { env.update("aws.nope", "x") }
    assert_raises(RailsCredentialsWeb::Environment::InvalidSecret) { env.update("aws", "x") }
    error = assert_raises(RailsCredentialsWeb::Environment::InvalidSecret) { env.update("hosts", "x") }
    assert_match(/holds a list/, error.message)
    assert_equal BASE + "hosts:\n  - a\n", read_credentials
  end
end
