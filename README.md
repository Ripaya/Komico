# Komico (`ripe.komico`)

**Komico** is a spacious, glassmorphic Flutter reader for Manga, Manhwa, Manhua, Webtoons, and Comics with zero-backend personal cloud sync (Google Drive / GitHub Secret Gists), deterministic multi-tier extension execution (Mihon Android APK bridge, Mangayomi Dart/JS runners, Local Archives), GPU shader upscaling, and vertical publisher Clips `[Alpha]`.

## Repository Structure
- `app/` — Flutter + Kotlin Android client (`ripe.komico`) with strict 5-module isolation (`reader`, `browser`, `fetcher`, `manager`, `settings`), Drift SQLite database, GPU Contrast-Adaptive Sharpening shader (`shaders/komico_upscale.frag`), Android Credential Manager Passkeys, and Kotlin `PathClassLoader` Mihon bridge (`ripe.komico/mihon_bridge`).
- `service/` — Zero-dependency Node.js 22 Companion Backend Service (`node:http` + `node:sqlite`) providing unique username reservation, single-use WebAuthn passkey challenge verification, server-side GitHub OAuth code exchange (keeping `GITHUB_CLIENT_SECRET` off client APKs), read-only AniList metadata fallback caching, allowlisted YouTube Atom RSS Clips aggregation, and channel-aware release update checks.
- `scripts/version.mjs` — Refined semantic versioning engine computing monotonic Android `versionCode` values and syncing `app/pubspec.yaml` and `service/package.json`.
- `.github/workflows/` — Refined CI/CD workflows for PR validation, rolling Alpha releases, versioned Beta/Stable releases, companion service tests, and automated semantic version bumps.

## Release Channels & Signing Isolation

| Channel | Trigger | Package ID | Build Flavor | Signing Key | GitHub Release Behavior |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Alpha** | Every push to `main` | `ripe.komico.a_dev` | `debug` (Dev panel unlocked) | Dedicated Alpha keystore | Rolling `alpha` prerelease updated in place |
| **Beta** | `v*-beta*` tags | `ripe.komico` | `beta` (Dev panel unlocked) | Shared Release keystore | Versioned prerelease per tag |
| **Stable** | `vX.Y.Z` tags | `ripe.komico` | `release` (Dev panel hidden) | Shared Release keystore | Versioned release pinned as **Latest** |

> Monotonic `versionCode` formula: `major * 10_000_000 + minor * 100_000 + patch * 1_000 + stageOffset` (`alpha`: `1..499`, `beta`: `501..998`, `stable`: `999`), guaranteeing seamless upgrades from Beta to Stable while keeping Alpha isolated on `.a_dev`.

## Local Verification
```bash
# Companion Backend Service & Versioning Tests (Node 22+)
cd service && npm test

# Resolve current build metadata
node scripts/version.mjs resolve --ref refs/heads/main --run-number 12

# Flutter analysis, unit tests, and Android build
cd app
flutter pub get
flutter analyze
flutter test
flutter build apk --release --dart-define=KOMICO_CHANNEL=stable --dart-define=KOMICO_FLAVOR=release
```
