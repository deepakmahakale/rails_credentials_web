# Rails Credentials Web

[![Gem Version](https://badge.fury.io/rb/rails_credentials_web.svg)](https://badge.fury.io/rb/rails_credentials_web)
[![CI](https://github.com/deepakmahakale/rails_credentials_web/actions/workflows/ci.yml/badge.svg)](https://github.com/deepakmahakale/rails_credentials_web/actions/workflows/ci.yml)

A web UI for Rails encrypted credentials. Mount it in your app, open `/credentials`, and browse, add and edit secrets without hand-editing YAML in `bin/rails credentials:edit`.

![Rails Credentials Web: secrets listed with types, notes, last-changed times and Rotate soon / Rotate now highlights](docs/screenshot.png)

## Features

- **Every credentials file as a tab:** `config/credentials.yml.enc` (shown as "shared") plus each `config/credentials/<name>.yml.enc`. The page opens on the file Rails is currently using. Files without a key show a lock.
- **Values stay masked.** They are never rendered into the page. Reveal, copy and edit each fetch a single value, and those responses are sent with `Cache-Control: no-store`.
- **Nested keys as dotted paths** (`aws.access_key_id`), with search by key name and a type for each value: String, Multiline, URL, Number, Boolean or List.
- **Add and edit** a secret's value, type and note. Editing changes only the lines that hold that value, so comments, key style (`:key:`, `"key":`) and layout elsewhere in the file are kept. Every write is parsed back and checked first: the changed secret must read back exactly, and every other secret must be unchanged.
- **Notes**, shown under the value. They are stored in a separate file and are never secret.
- **Last-changed times**, plus **Rotate soon** / **Rotate now** highlights for secrets that haven't changed in a while (see [Stale secrets](#stale-secrets)).
- **Sync** starts tracking secrets added outside the UI, for example with `bin/rails credentials:edit`.
- Keyboard: <kbd>n</kbd> opens the add form, <kbd>Esc</kbd> closes it.

## Install

```ruby
# Gemfile
gem "rails_credentials_web", group: :development
```

```sh
bundle install
bin/rails g rails_credentials_web:install
```

The generator adds this line to `config/routes.rb`:

```ruby
mount RailsCredentialsWeb::Engine, at: "/credentials" if Rails.env.development?
```

Restart your server and open http://localhost:3000/credentials.

The gem is only needed in development. The mount line refers to it only in development, so leaving it out of other environments is safe.

## Configuration

All settings are optional. Configure them in an initializer:

```ruby
# config/initializers/rails_credentials_web.rb
RailsCredentialsWeb.configure do |c|
  c.authorize     = ->(controller) { Rails.env.development? } # e.g. to allow requests from Docker
  c.current_user  = ->(controller) { controller.request.env["warden"]&.user&.email }
  c.metadata_path = "config/credentials_meta.yml"
end
```

| Setting | Default | What it does |
|---|---|---|
| `authorize` | Development only, local requests only (see [Security](#security)) | Receives the controller. Return `true` to allow the request. Anything else gets a 403. |
| `current_user` | `git config user.name`, else `$USER` | Receives the controller. Recorded as `updated_by` in the metadata file. |
| `metadata_path` | `config/credentials_meta.yml` | Where types, notes and times are stored, relative to `Rails.root`. |

## Security

- **Development and local requests only**, by default. If your app turns off Rails' host check (`config.hosts.clear`), requests also need a `localhost` or loopback `Host` header, so a malicious page can't reach the UI through DNS rebinding. A custom `authorize` replaces all of this, so make sure your rule is at least as strict.
- **Values never appear in the page, caches or logs.** Submitted values are filtered from your logs (`secret.value`), whether or not your app has Rails' default parameter filters.
- **CSRF protection** on every change.
- **Keys:** each file opens with its own key file (`config/master.key`, or `config/credentials/<name>.key`) and falls back to `RAILS_MASTER_KEY` only when that file is missing. Rails applies `RAILS_MASTER_KEY` only to the file it's using, but here every file is open at once, so a file's own key comes first.

## Supported values

| Type | Input | Written to YAML as |
|---|---|---|
| String | One line, can't be blank | A string, quoted when YAML needs it (e.g. `"00123"`, `"yes"`) |
| Multiline | Several lines | A block scalar (`key: \|`) |
| URL | Must have a scheme (`postgres://…`) | A string |
| Number | `42` or `3.5` | An integer or a float. `3.0` stays a float, but `3` is written as an integer. |
| Boolean | true / false | `true` / `false` |
| List | One item per line. Blank lines are dropped and spaces trimmed. | A list of strings. An edit keeps the list's style (`[a, b]` stays inline, and hyphen lists keep their indentation). New lists use hyphens. |

Saving an edit without changing the value (for example, only the note) doesn't touch the credentials file.

## The metadata file

`config/credentials_meta.yml` holds each secret's type, note, `created_at`, `updated_at` and `updated_by`. It **never holds values**, so commit it.

```yaml
default:                    # the credentials file ("default" is config/credentials.yml.enc)
  stripe.secret_key:
    type: string
    note: Live key. Rotate after any contractor offboarding.
    created_at: '2026-01-12T09:30:00Z'
    updated_at: '2026-11-02T16:05:00Z'
    updated_by: Ada
```

- `updated_at` is when the **value** last changed. Editing only the type or note doesn't move it.
- Secrets added outside the UI show as *untracked* until you change them here or press **Sync**. Sync can't know when a value really changed, so tracking starts at sync time: it sets `synced_at`, and the UI shows "tracked … ago" until the value is next changed in the UI.
- The file is rewritten on every save. Values you edit by hand are kept, but comments you add are not.

### Stale secrets

Secrets whose value hasn't changed for a while are highlighted. The limits are in days, at the top of the same file:

```yaml
stale_after_days:
  warning: 180   # yellow row, "Rotate soon"
  error: 365     # red row, "Rotate now"
  ignore:        # never flagged, in any credentials file
    - secret_key_base
    - active_record_encryption.*   # `*` matches anything, dots included
```

- `ignore` is for secrets you don't rotate on a schedule. Rotating `secret_key_base`, for example, signs everyone out, so it's ignored by default. An empty `ignore:` flags everything.
- This section is written with the defaults above the first time the file is saved. If a setting is invalid (for example `warning: 6 months`), the page fails with an error naming it.
- Untracked secrets have no date, so they're never flagged. Synced secrets count from the sync date.
- `stale_after_days` is a reserved top-level key, so don't name a credentials file `stale_after_days.yml.enc`.

## Limitations

- **No delete or rename yet.** Use `bin/rails credentials:edit`. The same goes for lists holding anything other than text (e.g. `ports: [80, 443]`), so numbers are never silently turned into strings.
- **Inline YAML parents.** If a parent key is written inline (`aws: {a: 1}`), or an edited value is an anchor used elsewhere, the whole file is rewritten instead of edited in place. Comments in that file are then lost, and the UI tells you.
- **Comments on list items.** Editing a hyphen list rewrites its item lines, so a comment at the end of an item line is dropped. Comments above and below the list are kept.
- **Keys containing dots.** A key such as `"api.v1": x` can't be told apart from `api: { v1: x }`, so it can't be revealed or edited.
- **File names.** Only credentials files named with letters, digits, `_` and `-` are listed (so not `staging.eu.yml.enc`).
- **Simultaneous saves** aren't guarded against. It's a local development tool, and the last save wins.
- **API-only apps** need the cookie, session and flash middleware added.
- **Rails 7.1+ and Ruby 3.1+.** CI tests Rails 7.1, 7.2, 8.0 and 8.1.

## Roadmap

1. **Stale and expiry reminders:** `expires_at` and `rotate_every` per secret, a filter for stale or expiring secrets, a `rake rails_credentials_web:check` task for CI, and a boot-time warning in development.
2. **Change requests:** a dev proposes changes in a request (stored as `config/rails_credentials_web/requests/*.yml`, with proposed values encrypted with the same key). A second dev reviews a masked diff per environment and approves it, and only then is it applied. Authors can't approve their own requests.
3. Delete and rename, with history in the metadata file.
4. A compare view across environments (which keys are missing in production).

## Development

```sh
bundle install
bundle exec rake test

# against another Rails version
BUNDLE_GEMFILE=gemfiles/rails_7_1.gemfile bundle install
BUNDLE_GEMFILE=gemfiles/rails_7_1.gemfile bundle exec rake test
```

The tests boot a small Rails app in a temp folder and drive the UI end to end, including CSRF, staleness, the security checks and the YAML editing cases.

### Releasing

Update `RailsCredentialsWeb::VERSION` and `CHANGELOG.md`, commit, then push a tag:

```sh
git tag v0.1.1 && git push origin v0.1.1
```

The release workflow runs the tests and publishes to RubyGems through trusted publishing (no API key).

## License

MIT. See [LICENSE](LICENSE).
