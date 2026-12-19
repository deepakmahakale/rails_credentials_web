# Rails Credentials Web

[![Gem Version](https://badge.fury.io/rb/rails_credentials_web.svg)](https://badge.fury.io/rb/rails_credentials_web)
[![CI](https://github.com/deepakmahakale/rails_credentials_web/actions/workflows/ci.yml/badge.svg)](https://github.com/deepakmahakale/rails_credentials_web/actions/workflows/ci.yml)

A web UI for Rails encrypted credentials. Mount it in your app, open `/credentials`, and browse, add and edit secrets without hand-editing YAML in `bin/rails credentials:edit`.

![Rails Credentials Web: secrets listed with types, notes, last-changed times and Rotate soon / Rotate now highlights](docs/screenshot.png)

## Features

- **Every credentials file as a tab:** `config/credentials.yml.enc` (shown as "shared") plus each `config/credentials/<name>.yml.enc`. The page opens on the file Rails is currently using. Files without a key show a lock.
- **Values stay masked.** They are never rendered into the page. Reveal, copy and edit each fetch a single value, and those responses are sent with `Cache-Control: no-store`.
- **Nested keys as dotted paths** (`aws.access_key_id`), with search by key name and a type for each value: String, Multiline, URL, Number, Boolean or List.
- **Add, edit and delete** a secret's value, type and note. Changes touch only the lines that hold that value, so comments, key style (`:key:`, `"key":`) and layout elsewhere in the file are kept. Every write is parsed back and checked first: the changed secret must read back exactly, and every other secret must be unchanged. Deleting the last key under a parent removes the parent too.
- **Activity log:** who added, changed, rotated, deleted or synced which secret, and when, per credentials file, with a **History** button on every secret (see [The activity log](#the-activity-log)).
- **Change requests:** propose a change instead of saving it, and someone else with the key reviews a masked diff and approves it, through your normal pull requests. You can require this for chosen files, such as production (see [Change requests](#change-requests)).
- **A CI check** that fails on keys due for rotation and on pending change requests, with no keys needed (see [CI check](#ci-check)).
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

It also adds `config/credentials_activity.jsonl merge=union` to `.gitattributes` (see [The activity log](#the-activity-log)). If you installed an earlier version, add that line yourself.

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
  c.require_approval_for = %w[production] # changes to config/credentials/production.yml.enc need a change request
end
```

| Setting | Default | What it does |
|---|---|---|
| `authorize` | Development only, local requests only (see [Security](#security)) | Receives the controller. Return `true` to allow the request. Anything else gets a 403. |
| `current_user` | `git config user.name`, else `$USER` | Receives the controller. Recorded as `updated_by` in the metadata file. |
| `metadata_path` | `config/credentials_meta.yml` | Where types, notes and times are stored, relative to `Rails.root`. |
| `activity_path` | `config/credentials_activity.jsonl` | Where the activity log is kept, relative to `Rails.root`. If you change it, update the `.gitattributes` line to match. |
| `requests_path` | `config/credentials_requests` | The folder for change request files, relative to `Rails.root`. |
| `require_approval_for` | `[]` (none) | Credentials files whose changes must go through a change request, by name (`"default"` is `config/credentials.yml.enc`), or `true` for all. |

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

## The activity log

Every add, value change, note or type change, delete and sync is appended to `config/credentials_activity.jsonl`, one JSON object per line. Like the metadata file it **never holds values**, so commit it, and your team shares the history.

```json
{"at":"2026-12-11T09:14:02Z","env":"default","event":"updated","key":"stripe.secret_key","by":"Priya Raman","stale":"error"}
```

- **Events:** `added`, `updated` (the value changed; `stale` is set when the key was flagged, i.e. it was a rotation), `edited` (only the note or type changed; `changed` lists which), `deleted`, `synced` (with `keys`).
- **The Activity page** (`/credentials/<file>/activity`, or the **Activity** switch) shows each credentials file's timeline, newest first. Click a person or a key to filter by them. The **History** button on a secret opens its own timeline.
- **Merging:** the generator adds `config/credentials_activity.jsonl merge=union` to `.gitattributes`. Lines are only ever appended, so when two branches both add events, git keeps both instead of reporting a conflict. The page sorts by time, so the order of lines doesn't matter.
- **History starts when you start using the UI.** Changes made with `bin/rails credentials:edit` aren't logged. Use **Sync** to start tracking those secrets.
- A deleted secret's entry in the metadata file is removed, but its events stay in the log.

## Change requests

Instead of saving a change, propose it. Someone else with the key reviews it and approves it, through your normal pull requests.

1. **Propose:** in the add or edit form, add a reason and click **Propose change** (or delete a secret in a file that requires approval). This saves a request file in `config/credentials_requests/`; `credentials.yml.enc` isn't touched.
2. **Open a pull request** with that file. The request is plain YAML, so the PR diff shows which keys, what kind of change, who and why. Only the new values are encrypted, with the target file's own key:
   ```yaml
   env: default
   title: Rotate Stripe key after contractor offboarding
   by: Priya Raman
   status: pending
   changes:
   - op: update
     key: stripe.secret_key
     type: string
   values: QSU99ilK4DGGdro/FC2x5Szb…   # sealed; only someone with the key can read it
   ```
3. **Review:** a teammate with the key checks out the branch and opens **Requests** in the UI. They see a masked diff (now → proposed, with a reveal for each value) and click **Approve and apply** or **Reject** (with a reason). They then commit the result to the same pull request.
4. **On approval** the changes are written with the same checks as any edit. The proposer is recorded as `updated_by` and the reviewer as `approved_by`, the activity log gets every step, and the sealed values are removed from the request file, which stays as a record.

The rules:
- You can't approve your own request; you can withdraw it.
- If one of the request's keys changed since it was proposed, the reviewer is warned and has to tick "apply anyway". Changes to other keys don't count, so approving one request doesn't block the next.
- **Required approval:** with `c.require_approval_for = %w[production]`, every add, edit and delete in that file becomes a change request. This is enforced on the server, not just hidden in the UI.
- Proposals never touch `credentials.yml.enc`, so two people proposing at once don't conflict. Only the reviewer writes the encrypted file.

**What makes this enforceable is your Git host, not this gem.** Names come from each developer's own `git config`, so make a `CODEOWNERS` rule require the right reviewers on the files involved:

```
# .github/CODEOWNERS
/config/credentials*   @your-org/platform
```

`/config/credentials*` covers the credentials files, `credentials_meta.yml`, the activity log and `credentials_requests/`. Turn on "Require review from Code Owners" for your main branch.

## CI check

```sh
bin/rails rails_credentials_web:check
```

It fails (exit status 1) when a secret is flagged **Rotate now** or a change request is still pending, and lists **Rotate soon** secrets without failing. It needs no keys: it reads only `credentials_meta.yml` and the request files.

```
Rotate now (changed over 365 days ago):
  default: stripe.secret_key (last changed 2025-11-03)
Pending change requests:
  default: Add SendGrid for transactional email by Priya Raman (config/credentials_requests/20261211-091402-add-sendgrid-for-transactional-email.yml)
Credentials check failed.
```

The gem has to be loaded where the check runs. Either run it with `RAILS_ENV=development`, or add the gem to the test group too (`group: [:development, :test]`; the mount line still only mounts it in development).

## Limitations

- **No rename yet**, and groups are deleted one secret at a time. Lists holding anything other than text (e.g. `ports: [80, 443]`) can be deleted but not edited, so numbers are never silently turned into strings. Use `bin/rails credentials:edit` for those.
- **Anyone can be anyone.** Names in the history and on change requests come from `git config user.name` (or your `current_user` setting), which each developer sets themselves. Treat them as a record, not proof. Your pull request review and `CODEOWNERS` are what enforce who may change what (see [Change requests](#change-requests)).
- **Inline YAML parents.** If a parent key is written inline (`aws: {a: 1}`), or an edited value is an anchor used elsewhere, the whole file is rewritten instead of edited in place. Comments in that file are then lost, and the UI tells you.
- **Comments on list items.** Editing a hyphen list rewrites its item lines, so a comment at the end of an item line is dropped. Comments above and below the list are kept.
- **Keys containing dots.** A key such as `"api.v1": x` can't be told apart from `api: { v1: x }`, so it can't be revealed or edited.
- **File names.** Only credentials files named with letters, digits, `_` and `-` are listed (so not `staging.eu.yml.enc`).
- **Simultaneous saves** aren't guarded against. It's a local development tool, and the last save wins.
- **API-only apps** need the cookie, session and flash middleware added.
- **Rails 7.1+ and Ruby 3.1+.** CI tests Rails 7.1, 7.2, 8.0 and 8.1.

## Roadmap

1. **Several changes in one request** (the request format already supports it; the form proposes one at a time).
2. **More reminders:** `expires_at` and `rotate_every` per secret, and a filter for stale or expiring secrets.
3. Rename, and a compare view across environments (which keys are missing in production).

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
