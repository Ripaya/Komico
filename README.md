# Komara (`ripe.komara`)

**Komara** (*Koma* = comic panel + *-ara* = constellation) is an offline-first, open-source sequential art reader, cross-medium library organizer, and sovereign community tracker for Manga, Manhwa, Webtoons, and Western Comics.

## Architecture Overview
- **Mobile & Cross-Platform Client (`app/`)**: Pure Flutter / Dart (Impeller engine, Material 3 Expressive *"Editorial Ink"* design system), Drift SQLite + FTS5 local database, GoRouter 4-tab navigation (`Home`, `Shelf`, `Browse`, `Settings`), Dual-Engine Reader (Tiled Webtoon, Continuous Vertical, LTR, RTL, Double-Page Spread), Offline Download Queue with Download Ahead, Local CBZ/CBR/ZIP/EPUB/PDF Vault (`ComicInfo.xml` + `.nomedia`), Legal Account WebView Sources with encrypted Keystore/Keychain cookies, Multi-Tracker Connectors (AniList, MAL, Jikan, Kitsu, MangaDex, ComicVine/OpenLibrary), Universal Importers/Exporters (`.tachibk`, `komara_backup.zip`, MAL XML, Kenmei CSV, League of Comic Geeks CSV), and strictly opt-in [`AnymeXExtensionRuntimeBridge`](https://github.com/RyanYuuki/AnymeXExtensionRuntimeBridge) integration (zero pre-installed repos).
- **Zero-Node.js Social Edge (`edge-python/`)**: Pure Python Cloudflare Worker (GA) + Cloudflare D1 with composite B-tree cursor pagination (`LIMIT <= 25`, zero `OFFSET`), Cloudflare Edge caching (`60–300s`), native Ed25519 signature verification, GitHub Gist sovereign vault verification, and daily open-source D1 snapshot exports.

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
flutter build apk --debug --flavor github --dart-define=KOMARA_ALLOW_EXTENSIONS=true
flutter build apk --debug --flavor playstore --dart-define=KOMARA_ALLOW_EXTENSIONS=false
```
