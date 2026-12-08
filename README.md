# Credentials Studio

A Doppler-style screen for Rails encrypted credentials. Mount it in your app, open `/credentials`, and you get:

- **Every credentials file as a tab**: `config/credentials.yml.enc` (shown as "shared") plus each `config/credentials/<env>.yml.enc`. Files with no key show a lock.
- **Masked values.** Values are never put into the page. They are fetched one at a time when you click reveal or copy, and those responses are sent with `Cache-Control: no-store`.
- **Nested keys flattened to dotted paths** (`aws.access_key_id`), with search, types (String, Multiline, URL, Number, Boolean) and "last changed" times.
- **Add secret:** key, type, value and an optional note. Comments and layout in your YAML are kept. Every write is re-parsed and checked before it touches the encrypted file.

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
  c.stale_after  = 60.days
end
```

The studio uses the same keys Rails uses: `RAILS_MASTER_KEY`, `config/master.key`, or `config/credentials/<env>.key`.

## The metadata file

`config/credentials_studio.yml` holds each secret's type, note, `created_at`, `updated_at` and `updated_by`. It **never holds values**, so commit it. Secrets added outside the studio appear as *untracked* until they're changed here.

Secrets not changed for `stale_after` (90 days by default) get a **Stale** badge. This is the start of the reminders feature.

## Roadmap

1. **Stale and expiry reminders:** set `expires_at` and `rotate_every` per secret; add a filter for stale or expiring secrets, a `rake credentials_studio:check` task for CI, and a boot-time warning in development.
2. **Change requests:** a dev proposes add/change/delete operations in a request (stored as `config/credentials_studio/requests/*.yml`, holding the proposed values encrypted with the same key). A second dev reviews a masked diff per environment, approves it, then applies it to the config. The author can't approve their own request.
3. Edit, delete and rename, with history in the metadata file.
4. A compare view across environments (which keys are missing in production).

## Limitations (v0.1)

- Only adding is supported. You can't edit or delete a secret yet; use `bin/rails credentials:edit` for that.
- If a parent key uses inline YAML (`aws: {a: 1}`), the file is rewritten instead of edited in place. When that happens, comments are lost and the UI tells you.
- Needs a session/flash, so it won't work in API-only apps unless you add the cookie/session middleware.
- Tested on Rails 6.1 and written for 7.x/8.x (Ruby 3.0+).
