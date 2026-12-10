# Rails Credentials Web

[![Gem Version](https://badge.fury.io/rb/rails_credentials_web.svg)](https://badge.fury.io/rb/rails_credentials_web)
[![CI](https://github.com/deepakmahakale/rails_credentials_web/actions/workflows/ci.yml/badge.svg)](https://github.com/deepakmahakale/rails_credentials_web/actions/workflows/ci.yml)

A web UI for Rails encrypted credentials. Mount it in your app, open `/credentials`, and you get:

- **Every credentials file as a tab**: `config/credentials.yml.enc` (shown as "shared") plus each `config/credentials/<env>.yml.enc`. Files with no key show a lock.
- **Masked values.** Values are never put into the page. They are fetched one at a time when you click reveal or copy, and those responses are sent with `Cache-Control: no-store`.
- **Nested keys flattened to dotted paths** (`aws.access_key_id`), with search, types (String, Multiline, URL, Number, Boolean, List) and "last changed" times.
- **Lists of text** (`domains: [a, b]` or one `- item` per line) are edited one item per line. An edit keeps the list's style: `[a, b]` stays on one line, and hyphen lists keep their indentation. New lists are written with hyphens.
- **Add and edit secrets:** key, type, value and an optional note. Editing changes only the lines that hold that value, so comments (including the one at the end of that line), key style and layout in your YAML are kept. Every write is re-parsed and checked before it touches the encrypted file: the changed secret must read back exactly, and every other secret must be unchanged.
- **Sync:** secrets added outside the UI (e.g. with `bin/rails credentials:edit`) show as *untracked*. The **Sync** button on a tab starts tracking all of them in that file. No values are copied.

## Install

```ruby
# Gemfile
gem "rails_credentials_web", group: :development
```

It only runs in development, so it doesn't need to be in production. The mount line below only refers to it in development, so leaving the gem out of other environments is safe.

```sh
bundle install
bin/rails g rails_credentials_web:install   # adds the mount line below
```

```ruby
# config/routes.rb
mount RailsCredentialsWeb::Engine, at: "/credentials" if Rails.env.development?
```

Then open http://localhost:3000/credentials.

## Security defaults

By default it only runs in **development** and only for **local requests**. To change that, for example inside Docker or behind your own admin auth:

```ruby
# config/initializers/rails_credentials_web.rb
RailsCredentialsWeb.configure do |c|
  c.authorize    = ->(controller) { Rails.env.development? }             # e.g. allow from Docker
  c.current_user = ->(controller) { controller.request.env["warden"]&.user&.email }
end
```

It uses the same keys Rails uses: `RAILS_MASTER_KEY`, `config/master.key`, or `config/credentials/<env>.key`.

## The metadata file

`config/credentials_meta.yml` holds each secret's type, note, `created_at`, `updated_at` and `updated_by`. It **never holds values**, so commit it. Secrets added outside the UI appear as *untracked* until they're changed here or picked up with **Sync**. Sync can't know when a value really last changed, so tracking starts at sync time: it sets `synced_at`, and the UI shows "tracked … ago" instead of "… ago" until the value is next changed in the UI.

`updated_at` is when the *value* last changed. Editing only a secret's type or note doesn't move it.

### Stale secrets

Secrets whose value hasn't changed for a while are highlighted. The limits are in days, set at the top of the same file:

```yaml
# config/credentials_meta.yml
stale_after_days:
  warning: 180   # yellow row, "Rotate soon" badge
  error: 365     # red row, "Rotate now" badge
  ignore:        # never flagged, in any credentials file
    - secret_key_base
    - active_record_encryption.*   # `*` matches anything, dots included
```

`ignore` is for secrets you don't rotate on a schedule. Rotating `secret_key_base`, for example, signs everyone out, so it's ignored by default. Leave `ignore:` empty to flag everything.

It writes this section with the defaults above the first time it saves the file. Untracked secrets have no date, so they're never flagged. Synced secrets count from the sync date. `stale_after_days` is a reserved top-level key, so don't name a credentials file `stale_after_days.yml.enc`. This is the start of the reminders feature.

## Roadmap

1. **Stale and expiry reminders:** set `expires_at` and `rotate_every` per secret; add a filter for stale or expiring secrets, a `rake rails_credentials_web:check` task for CI, and a boot-time warning in development.
2. **Change requests:** a dev proposes add/change/delete operations in a request (stored as `config/rails_credentials_web/requests/*.yml`, holding the proposed values encrypted with the same key). A second dev reviews a masked diff per environment, approves it, then applies it to the config. The author can't approve their own request.
3. Delete and rename, with history in the metadata file.
4. A compare view across environments (which keys are missing in production).

## Limitations (v0.1)

- You can add and edit, but not delete or rename; use `bin/rails credentials:edit` for that. The same goes for lists holding anything other than text (e.g. `ports: [80, 443]`), so numbers aren't silently turned into strings.
- Editing a hyphen list rewrites its item lines, so a comment at the end of an item line is dropped. Comments above and below the list are kept.
- If a parent key uses inline YAML (`aws: {a: 1}`), or an edited value is an anchor that's aliased elsewhere, the file is rewritten instead of edited in place. When that happens, comments are lost and the UI tells you.
- Needs a session/flash, so it won't work in API-only apps unless you add the cookie/session middleware.
- Requires Rails 7.1+ and Ruby 3.1+. CI tests Rails 7.1, 7.2, 8.0 and 8.1.
- Two people saving at the same moment isn't guarded against (it's a local development tool); the last save wins.

## Development

```sh
bundle install
bundle exec rake test
```

The tests boot a small Rails app in a temp folder and drive the UI end to end, including CSRF, staleness and the YAML editing cases.
