# Komara (`ripe.komara`)

**Komara** (*Koma* = comic panel + *-ara* = constellation) is an offline-first, open-source sequential art reader, cross-medium library organizer, and sovereign community tracker for Manga, Manhwa, Webtoons, and Western Comics.

## Repository Structure
- `app/` — Flutter / Dart client (Impeller engine, Material 3 Expressive *"Editorial Ink"* design system), Drift SQLite + FTS5 local database, GoRouter 4-tab navigation (`Home`, `Shelf`, `Browse`, `Settings`), Dual-Engine Reader, Offline Download Queue, Local CBZ/CBR/ZIP/EPUB/PDF Vault, Legal Account WebView Sources, Multi-Tracker Connectors, Universal Importers/Exporters, and strictly opt-in [`AnymeXExtensionRuntimeBridge`](https://github.com/RyanYuuki/AnymeXExtensionRuntimeBridge) integration.
- `edge-python/` — Pure Python Cloudflare Worker (GA) + Cloudflare D1 with composite B-tree cursor pagination (`LIMIT <= 25`, zero `OFFSET`), Cloudflare Edge caching (`60–300s`), native Ed25519 signature verification, GitHub Gist sovereign vault verification, and daily open-source D1 snapshot exports.
- `docs/` — Architecture blueprint and project documentation.

## Release Channels & Signing
Komara ships three distinct release channels to isolate unstable development builds from user-facing releases:

| Channel | Release Cadence | Package ID (`github` / `playstore`) | Signing Key | GitHub Release Behavior |
| :--- | :--- | :--- | :--- | :--- |
| **Alpha** | Rolling (every `main` push) | `ripe.komara.a_dev` / `ripe.komara.clean.a_dev` | Dedicated Alpha keystore | Single rolling `alpha` prerelease (updates in place) |
| **Beta** | Per version (`v*-beta*` tags) | `ripe.komara` / `ripe.komara.clean` | Shared Release keystore | Versioned prerelease per tag |
| **Stable** | Per version (`v*` tags) | `ripe.komara` / `ripe.komara.clean` | Shared Release keystore | Versioned release, pinned as **Latest** |

> **Why `.a_dev`?** Android `applicationId` segments do not permit hyphens (`-`), so `.a_dev` is used alongside a separate Alpha signing key to guarantee Alpha builds can never cross-update with Beta or Stable.

## Legal Safe Harbor
Komara never hosts, bundles, or redistributes copyrighted chapters or third-party extension repositories. It ships with zero pre-installed repos; optional extension support is disabled by default (`github` flavor) and omitted at compile time in the `playstore` (`ripe.komara.clean`) flavor.

## Local Verification
```bash
# Edge Python Worker unit & EXPLAIN QUERY PLAN tests
python3 -m unittest discover -s edge-python/tests -v

# Flutter analysis, unit/widget tests, and Android APKs
cd app
flutter pub get
flutter analyze
flutter test
flutter build apk --debug --flavor github --dart-define=KOMARA_ALLOW_EXTENSIONS=true --dart-define=KOMARA_CHANNEL=alpha
flutter build apk --debug --flavor playstore --dart-define=KOMARA_ALLOW_EXTENSIONS=false --dart-define=KOMARA_CHANNEL=alpha
```
