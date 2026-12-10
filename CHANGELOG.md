# Changelog

## 0.1.0

First release.

- Web UI for Rails encrypted credentials, mounted at `/credentials`: every credentials file as a tab, values masked until revealed or copied.
- Add and edit secrets (String, Multiline, URL, Number, Boolean, List) without losing YAML comments or layout; every write is checked before it touches the encrypted file.
- Lists of text in either style (`[a, b]` or `- item` lines), kept in their style when edited.
- Notes, types and change times in `config/credentials_meta.yml` (never values); **Sync** starts tracking secrets added outside the UI.
- "Rotate soon" / "Rotate now" highlights for secrets not changed in `stale_after_days` (180 / 365 by default), with an `ignore` list.
- Development-only and local-only by default.
