# Changelog

## 0.2.0

### Added

- **Delete a secret** from its row (asks for confirmation first). Like add and edit, only that secret's lines change, comments elsewhere are kept, and the result is verified before it's written. Parent keys left empty are removed too. Its metadata entry is removed; its history stays in the activity log.
- **Activity log:** `config/credentials_activity.jsonl` records who added, changed, rotated (a value change on a key flagged Rotate soon or Rotate now), edited the note or type of, deleted or synced which secret, and when. It never holds values, and is meant to be committed. Configurable with `activity_path`.
- **Activity page** per credentials file (`/credentials/<file>/activity`), grouped by day and filterable by person or key, plus a **History** button on every secret.
- The install generator adds `config/credentials_activity.jsonl merge=union` to `.gitattributes`, so log lines added on two branches merge without conflicts. **Existing installs:** add that line yourself.
- **Change requests:** **Propose change** saves an add, edit or delete as a request file in `config/credentials_requests/` instead of writing the credentials. The file is readable YAML (keys, kind of change, who, why) with only the new values sealed with the target file's key, so it reviews well in a pull request. A teammate with the key reviews a masked diff on the new **Requests** page and approves (which applies it, recording `approved_by`) or rejects it with a reason. You can't approve your own request. A request is flagged out of date only when one of its own keys changed since it was proposed (checked with HMACs made with the file's key, which reveal nothing about values). Request files from pull requests are loaded with `YAML.safe_load` and checked for shape.
- **`require_approval_for`:** files whose changes must go through a change request (e.g. `%w[production]`), enforced on the server. `requests_path` sets where requests are saved.
- **`bin/rails rails_credentials_web:check`** for CI: fails on secrets flagged Rotate now and on pending change requests, lists Rotate soon. It needs no keys.
- README: change requests, `CODEOWNERS` setup and the CI check.

### Fixed

- Opening `/credentials` no longer fails with a `NoMethodError` when the app sets `config.hosts = nil`. The local `Host` check still applies in that case.

## 0.1.1

### Security

- **DNS rebinding:** if the app turns off Rails' host check (`config.hosts.clear`), the default `authorize` rule now also requires a `localhost` or loopback `Host` header. Before, a malicious web page could reach the UI through a rebound domain and read secrets. Upgrade if your development config clears `config.hosts`.
- **Logs:** submitted values (`secret.value`) are now filtered from logs even when the app has no parameter filters of its own. Apps with Rails' default filters (which include `:secret`) were not affected.
- **YAML in list items:** items typed into a list are no longer parsed with `YAML.unsafe_load`, so a tag such as `!ruby/class Some::Name` can't make Ruby load a class.

### Fixed

- With `RAILS_MASTER_KEY` set, every file was opened with it, so other files (e.g. production) reported "The key doesn't decrypt this file" even when their own key file was present. Each file now uses its own key file and falls back to `RAILS_MASTER_KEY` only when that file is missing. The page shows which key was used.
- A key file of the wrong length crashed the page with a 500 error. It now shows "The key doesn't decrypt this file".
- Credentials files whose names the routes can't serve (e.g. `staging.eu.yml.enc`) showed a tab that led to a 404. They are no longer listed.
- Notes are trimmed the same way when a secret is added and when it's edited.

### Changed

- Invalid form input raises `RailsCredentialsWeb::InvalidSecret`, replacing `RailsCredentialsWeb::Environment::InvalidSecret` and the `ArgumentError` from `Secret.coerce`. Other errors are no longer shown as form errors, so bugs fail loudly instead.
- Revealing a key that doesn't exist returns an empty 404 instead of a JSON body.
- README: screenshot, configuration table, supported value types, and more precise limitations.

## 0.1.0

First release.

- Web UI for Rails encrypted credentials, mounted at `/credentials`: every credentials file as a tab, values masked until revealed or copied.
- Add and edit secrets (String, Multiline, URL, Number, Boolean, List) without losing YAML comments or layout; every write is checked before it touches the encrypted file.
- Lists of text in either style (`[a, b]` or `- item` lines), kept in their style when edited.
- Notes, types and change times in `config/credentials_meta.yml` (never values); **Sync** starts tracking secrets added outside the UI.
- "Rotate soon" / "Rotate now" highlights for secrets not changed in `stale_after_days` (180 / 365 by default), with an `ignore` list.
- Development-only and local-only by default.
