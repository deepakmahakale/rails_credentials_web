# Credentials Studio

A Doppler-style screen for Rails encrypted credentials. Mount it in your app, open `/credentials`, and you get:

- **Every credentials file as a tab**: `config/credentials.yml.enc` (shown as "shared") plus each `config/credentials/<env>.yml.enc`. Files with no key show a lock.
- **Masked values.** Values are never put into the page. They are fetched one at a time when you click reveal or copy, and those responses are sent with `Cache-Control: no-store`.
- **Nested keys flattened to dotted paths** (`aws.access_key_id`), with search, types (String, Multiline, URL, Number, Boolean) and "last changed" times.
- **Add and edit secrets:** key, type, value and an optional note. Editing changes only the lines that hold that value, so comments (including the one at the end of that line), key style and layout in your YAML are kept. Every write is re-parsed and checked before it touches the encrypted file: the changed secret must read back exactly, and every other secret must be unchanged.
- **Sync:** secrets added outside the studio (e.g. with `bin/rails credentials:edit`) show as *untracked*. The **Sync** button on a tab starts tracking all of them in that file. No values are copied.

## Install

```ruby
# Gemfile
gem "credentials_studio", path: "vendor/credentials_studio" # or git: / rubygems once published
```

```sh
bundle install
bin/rails g credentials_studio:install   # adds the mount line below
```

```ruby
# config/routes.rb
mount CredentialsStudio::Engine, at: "/credentials" if Rails.env.development?
```

Then open http://localhost:3000/credentials.

## Security defaults

By default it only runs in **development** and only for **local requests**. To change that, for example inside Docker or behind your own admin auth:

```ruby
# config/initializers/credentials_studio.rb
CredentialsStudio.configure do |c|
  c.authorize    = ->(controller) { Rails.env.development? }             # e.g. allow from Docker
  c.current_user = ->(controller) { controller.request.env["warden"]&.user&.email }
end
```

The studio uses the same keys Rails uses: `RAILS_MASTER_KEY`, `config/master.key`, or `config/credentials/<env>.key`.

## The metadata file

`config/credentials_studio.yml` holds each secret's type, note, `created_at`, `updated_at` and `updated_by`. It **never holds values**, so commit it. Secrets added outside the studio appear as *untracked* until they're changed here or picked up with **Sync**. Sync can't know when a value really last changed, so tracking starts at sync time: it sets `synced_at`, and the UI shows "tracked … ago" instead of "… ago" until the value is next changed in the studio.

`updated_at` is when the *value* last changed. Editing only a secret's type or note doesn't move it.

### Stale secrets

Secrets whose value hasn't changed for a while are highlighted. The limits are in days, set at the top of the same file:

```yaml
# config/credentials_studio.yml
stale_after_days:
  warning: 180   # yellow row, "Rotate soon" badge
  error: 365     # red row, "Rotate now" badge
  ignore:        # never flagged, in any credentials file
    - secret_key_base
    - active_record_encryption.*   # `*` matches anything, dots included
```

`ignore` is for secrets you don't rotate on a schedule. Rotating `secret_key_base`, for example, signs everyone out, so it's ignored by default. Leave `ignore:` empty to flag everything.

The studio writes this section with the defaults above the first time it saves the file. Untracked secrets have no date, so they're never flagged. Synced secrets count from the sync date. `stale_after_days` is a reserved top-level key, so don't name a credentials file `stale_after_days.yml.enc`. This is the start of the reminders feature.

## Roadmap

1. **Stale and expiry reminders:** set `expires_at` and `rotate_every` per secret; add a filter for stale or expiring secrets, a `rake credentials_studio:check` task for CI, and a boot-time warning in development.
2. **Change requests:** a dev proposes add/change/delete operations in a request (stored as `config/credentials_studio/requests/*.yml`, holding the proposed values encrypted with the same key). A second dev reviews a masked diff per environment, approves it, then applies it to the config. The author can't approve their own request.
3. Delete and rename, with history in the metadata file.
4. A compare view across environments (which keys are missing in production).

## Limitations (v0.1)

- You can add and edit, but not delete or rename; use `bin/rails credentials:edit` for that. Lists (`hosts: [a, b]`) can't be edited in the studio either.
- If a parent key uses inline YAML (`aws: {a: 1}`), or an edited value is an anchor that's aliased elsewhere, the file is rewritten instead of edited in place. When that happens, comments are lost and the UI tells you.
- Needs a session/flash, so it won't work in API-only apps unless you add the cookie/session middleware.
- Tested on Rails 6.1 and written for 7.x/8.x (Ruby 3.0+).
