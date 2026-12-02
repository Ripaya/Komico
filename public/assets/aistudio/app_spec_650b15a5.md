# Komico (`ripe.komico`) — Production AI Agent Build Specification

---

## 0. AI AGENT EXECUTION RULES (STRICT — DO NOT VIOLATE)
You are building **Komico** (`ripe.komico`), a production-ready **Flutter** application for reading Manga, Manhwa, Manhua, Webtoons, and Comics. Follow these rules with **zero deviation**:

1. **No Scope Creep:** Do **NOT** invent, add, or twist features that are not explicitly specified in this document (e.g., no social feeds, no chat, no AniList account tracking/sync, no central backend server, no extra navigation tabs).
2. **Exact Naming & UI Terminology:**
   * Display Name: **Komico** | Package / App ID: **`ripe.komico`**.
   * Bottom Navigation must have **strictly 4 tabs** in this exact order: **Home**, **Clips** *(badged `ALPHA`)*, **Browse**, **Settings**.
   * Never expose internal module names (`Controller`, `Fetcher`, `Manager`) in the user-facing UI.
3. **Zero Clutter Rule:**
   * The **"How this works [?]"** helper is **ONLY** allowed during **Onboarding** (and as a single text link inside **Settings → About & Help**). Do **NOT** add `[?]` icons to Home, Clips, Browse, or Reader.
   * Use **no heavy top app bars**. Headers must be minimal and collapsible (fade/collapse on scroll) or omitted entirely.
4. **Spacious, Eye-Friendly UI:**
   * Every interactive element must have a minimum touch target of `48x48dp`.
   * Default font sizes and icons must be generous and readable, scaled dynamically by a global **UI Scale** multiplier (`0.85` to `1.35`, default `1.05`).
5. **Strict Module Isolation:**
   * `reader` must **never** make network calls; it only renders local/cached images provided by `fetcher`.
   * `browser` and `reader` must **never** write directly to cloud or local storage; all persistence passes through `manager`.
6. **No Placeholders or Stubs:** Implement every specified pipeline (Mihon Kotlin bridge, Mangayomi runners, AniList GraphQL fallback, YouTube RSS + `youtube_explode_dart` Clips, Google Drive / GitHub Gist sync) cleanly and completely.

---

## 1. Tech Stack & Dependencies

* **Framework:** Flutter (latest stable) + Dart (null-safe)
* **Android Native Layer:** Kotlin + Coroutines + OkHttp3 (for Mihon extension bridge)
* **State Management:** `flutter_riverpod`
* **Local Database:** `drift` (SQLite) for library, reading history, download queue, and canonical series index
* **Secure Storage:** `flutter_secure_storage` (OAuth tokens, Passkey metadata)
* **Networking:** `dio` + `cookie_jar`
* **WebView:** `flutter_inappwebview` (Cloudflare bypass + shared cookies with Kotlin OkHttp)
* **Video (Clips):** `youtube_explode_dart` + `media_kit` + `media_kit_video`
* **Mangayomi Runtime:** `dart_eval` (Dart extensions) + `flutter_qjs` (JS extensions)
* **Cloud Sync:** `googleapis` (Google Drive `appDataFolder` / dedicated `Komico` folder) + GitHub REST API (Secret Gists)
* **Auth & Passkeys:** `google_sign_in`, `flutter_appauth` (GitHub OAuth), Android Credential Manager (`passkeys` / native Kotlin `CredentialManager` bridge)
* **Crash Reporting:** `sentry_flutter` (enabled only if user grants diagnostic permission)

---

## 2. Project Directory Structure (5-Module Isolation)

```text
komico/
├── android/
│   └── app/src/main/kotlin/ripe/komico/
│       ├── MainActivity.kt
│       ├── mihon/
│       │   ├── MihonBridgePlugin.kt        # MethodChannel handler
│       │   ├── ExtensionLoader.kt          # PackageManager + PathClassLoader
│       │   ├── SharedCookieJar.kt          # Synced with flutter_inappwebview
│       │   └── MihonSerializer.kt          # SManga/SChapter/Page -> JSON
│       └── passkey/
│           └── PasskeyManagerPlugin.kt     # Android CredentialManager bridge
├── lib/
│   ├── main.dart                           # Entry point & BuildFlavor config
│   ├── app/
│   │   ├── theme/                          # Palette, Glassmorphism, UI Scale
│   │   └── navigation/                     # 4-Tab floating glass navbar
│   ├── onboarding/                         # Login, Profile/Passkey, Prefs, Permissions
│   ├── modules/
│   │   ├── reader/                         # Full-screen canvas, layouts, upscaler, HUD
│   │   ├── browser/                        # Sources, Extensions, Repos, Global Search, WebView
│   │   ├── fetcher/                        # ExtensionSource contract, Mihon/Mangayomi runners, AniList fallback, Clips RSS/Video
│   │   ├── manager/                        # Drift DB, Cloud Sync (Drive/Gist), Deduplicator, Downloads, Sentry
│   │   └── settings/                       # Internal: Controller (Release vs Beta/Debug gating)
│   └── screens/
│       ├── home/                           # Continue Reading, Library, Recommendations, Popular
│       └── clips/                          # Full-screen vertical Clips [Alpha] player
└── assets/
    ├── icon/                               # App icon & splash assets
    └── config/
        └── clips_channels.json             # Curated official YouTube channels
```

---

## 3. Design System & Visual Tokens

### 3.1 App Icon & Splash
* **Icon:** Close-up, soft 3D-style pastel icon on a solid warm cream background (`#FFF2DF`). Top-left corner: bottom edge/corner of an open peach-orange book (`#F8B37F`) with thick layered cream pages peeking into frame. Hanging from the book by a short, thin blue string loop: a prominent, rounded royal blue tag (`#3869F4`) tilted diagonally in the foreground with a bold cream capital letter **"K"** in a clean sans-serif font. Smooth shading, soft lighting, rounded edges, zero outlines/borders.
* **Opening Animation:** Smooth 600ms fade/scale splash transition directly into Onboarding (if unauthenticated) or Home.

### 3.2 Color Palette & Surfaces
* **Canvas Background:** `#141414` (deep matte dark)
* **Top Ambient Glow:** Radial gradient glow `#7E49B3` at `18%` opacity drifting subtly at the top of the viewport
* **Primary Accent:** `#3869F4` (Royal Blue)
* **Glass Surface:** `#FFFFFF` at `6%–10%` opacity, `BackdropFilter(sigmaX: 16, sigmaY: 16)`, `1px` border `#FFFFFF` at `12%` opacity, `borderRadius: 20`
* **Text:** Primary `#F5F5F5`, Secondary `#A8A8B3`

### 3.3 Spaciousness & Scaling
* **Screen Horizontal Padding:** `20.0` (scaled)
* **Section Vertical Gap:** `28.0` (scaled)
* **Card Border Radius:** `16.0`
* **Global `uiScale` Provider:** Wraps `MediaQuery.textScaler` and spacing/icon tokens (`0.85x` to `1.35x`, default `1.05x`), editable live in **Settings → Appearance**.

---

## 4. Accounts, Zero-Backend Cloud Sync & Onboarding

### 4.1 Login / Sign-Up Screen
* **Title:** Large typography: **"Log in to your Komico account"**.
* **Background Animation:** Custom `CustomPainter` rendering radial grid-styled glass strips rotating slowly clockwise around a pivot at the **bottom-left corner** (`Offset(0, screenHeight)`). Strips subtly refract the moving `#7E49B3` top glow over `#141414`, covered by a soft blur so buttons remain the focal point.
* **Buttons:**
  * **Continue with Google** — Solid blue button (`#4285F4`). Syncs data to a dedicated `Komico` folder in the user's **Google Drive**.
  * **Continue with GitHub** — Pure black button (`#000000`) with subtle `1px` light border. Syncs data to a private **GitHub Secret Gist** (`komico_vault`).
  * **New Account Prompt:** *"If you are new here, click [here] to start by creating an account."*
  * **Continue as Guest** — Translucent, subtly faded button at the bottom. Local-only storage with manual `.komico` backup export/import.
* **Footer (Mandatory Gate):**
  * Unchecked checkbox: `[ ] I accept the [Privacy Policy]` (tapping opens modal sheet).
  * Unchecked checkbox: `[ ] I accept the [Terms and Conditions]` (tapping opens modal sheet).
  * Helper link: **"How accounts work [?]"** (circle-outlined `?` opens a bottom sheet explaining Google Drive vs. GitHub Gist vs. Guest pros/cons and why no central server is used).
  * **Rule:** All auth/guest buttons remain disabled until both checkboxes are checked.
* **One-Account Rule:** On sign-up, check if a Komico vault already exists in the user's Google Drive or GitHub Gists. If it exists, **reject new account creation** and prompt the user to **Log in** instead.

### 4.2 Cloud Storage JSON Schemas (Zero-Backend)
Store these exact 4 JSON files in the user's Google Drive folder or GitHub Secret Gist:
1. `profile.json`: `{ "username": "string", "nickname": "string", "avatarBase64": "string|null", "passkeyCredentialId": "string", "createdAt": "ISO8601" }`
2. `preferences.json`: `{ "formats": { "webtoon": "like|neutral|dislike", "manhwa": "...", "manhua": "...", "manga": "...", "comic": "..." }, "uiScale": 1.05, "readerDefaults": { ... } }`
3. `library.json`: `{ "shelves": ["Reading", "Completed", "Plan to Read"], "entries": [ { "canonicalId": "string", "sourceId": "string", "seriesUrl": "string", "title": "string", "shelf": "string", "addedAt": "ISO8601" } ] }`
4. `history.json`: `{ "items": [ { "canonicalId": "string", "sourceId": "string", "chapterUrl": "string", "chapterNumber": 12.0, "pageIndex": 14, "updatedAt": "ISO8601" } ] }`

### 4.3 First-Time Onboarding Flow (4 Steps)
Every onboarding step includes the **"How this works [?]"** button in the top-right corner.
1. **Profile & Passkey:**
   * Inputs: **Nickname** (required, shown in UI), **Username** (required, unique handle checked against a GitHub uniqueness index/registry for future community features), **Profile Picture** (optional).
   * On Continue: Invoke `PasskeyManagerPlugin.kt` (Android Credential Manager) to generate a unique Passkey bound to `username`, save `passkeyCredentialId` to `profile.json`, and push to Google Drive / GitHub Gist.
2. **Content Preferences:**
   * Interactive pill cards for **Webtoons, Manhwa, Manhua, Manga, Comics**.
   * Tapping cycles state: **Like** (Blue) → **Neutral** (Gray) → **Dislike** (Muted/Crossed).
   * **Behavior:** `Like` = prioritized in Home & Clips; `Neutral` = occasionally suggested; `Dislike` = hidden everywhere unless explicitly searched.
3. **Permissions:**
   * Individual glass panels for **Storage/Downloads**, **Notifications**, and **Crash Diagnostics (Optional)**, each with a direct **Grant** button triggering the native Android permission dialog.
4. **Completion:**
   * *"Happy Reading"* screen with a single **"Start Journey"** button that marks onboarding complete and navigates to **Home**.

---

## 5. Navigation: 4-Tab Floating Glass Capsule
Render a floating, blurred glass bottom navigation bar (`height: 68`, horizontal margin `20`, bottom margin `16`, `borderRadius: 34`) with **strictly 4 items**:
1. **Home** (`Icons.home_rounded`)
2. **Clips** (`Icons.play_circle_rounded` + tiny `ALPHA` pill badge)
3. **Browse** (`Icons.explore_rounded`)
4. **Settings** (`Icons.settings_rounded`)

---

## 6. Tab 1: Home (Reading Hub, Library & Discovery)
* **Header:** Minimal collapsible header with only a single **Search** icon on the right (jumps to Browse Global Search). No clutter, no `[?]` icon.
* **Vertical Layout Order:**
  1. **Continue Reading Card:** Prominent glass card showing the most recently read series from `history.json`, cover art, chapter number, progress bar, and a large **Resume** button launching the **Reader**.
  2. **Library Section:** Spacious horizontal/grid preview of the user's saved titles from `library.json`, with quick shelf filter pills (*All*, *Reading*, *Completed*, *Plan to Read*, *Downloaded*) and a **"View All"** button that opens the full Library view.
  3. **Recommendations:** Horizontal carousels populated from active extensions filtered by **Liked** (primary) and **Neutral** (secondary) formats. **Disliked** formats are strictly excluded.
  4. **Popular:** At the bottom of Home, a spacious 2-column (or 3-column on tablets) list/grid of **Popular** titles aggregated from active extensions.

### 6.1 AniList Metadata Fallback (No Account Tracking)
* **Primary:** Always fetch series data from the installed extensions first.
* **Fallback Trigger:** If an extension returns a broken/missing cover, empty description, missing format/genres, or fails metadata parsing, the **Fetcher** executes a silent GraphQL POST to `https://graphql.anilist.co`:
  ```graphql
  query ($search: String) {
    Media(search: $search, type: MANGA) {
      id
      title { romaji english native }
      coverImage { extraLarge large }
      description(asHtml: false)
      format
      genres
      synonyms
    }
  }
  ```
* **Strict Rule:** Do **NOT** build AniList OAuth, tracking, or list syncing. AniList is strictly a read-only metadata fallback.

### 6.2 Deduplication & Canonical Matching (`manager/deduplicator.dart`)
Prevent duplicate cards across Recommendations, Popular, and Global Search:
1. **Normalize:** Lowercase title, strip punctuation/brackets, remove common release tags (`(Official)`, `[Color]`, `Webtoon`, `Manga`).
2. **Match:** Compute Jaro-Winkler similarity (`>= 0.88`) against existing normalized titles and known synonyms.
3. **Group:** Merge matches under one `canonicalId` card. Tapping a grouped card lets the user select which installed extension to read from.

---

## 7. Tab 2: Clips `[Alpha]`
* **Badge:** Display a clean, subtle **`ALPHA`** tag in the top-left overlay.
* **UI:** Full-screen vertical `PageView.builder` (TikTok/Shorts style) with smooth preloading of the next 2 videos.
* **Overlay (Minimal):** Series title, format badge, mute/unmute button, and a prominent royal blue (`#3869F4`) **"Read Now"** pill button.
* **"Read Now" Action:** Extract the clean series title from the YouTube video title, switch to **Browse**, and trigger an immediate Global Search for that title so the user can open it in one tap.

### 7.1 Curated Official Channels (`assets/config/clips_channels.json`)
Categorize channels by format so the **Fetcher** filters them using the user's **Like / Neutral / Dislike** preferences:
* **Webtoon / Manhwa:** WEBTOON (`@webtoonofficial`), Tapas (`@tapas_app`), Tappytoon (`@Tappytoon`), Manta Comics (`@MantaComics`), KakaoPage (`@kakaopage`).
* **Manga:** VIZ Media (`@vizmedia`), Jump Channel (`@JumpChannel`), Kodansha (`@kodansha`), Yen Press (`@YenPress`), Seven Seas (`@SevenSeasEntertainment`).
* **Comics:** Marvel (`@Marvel`), DC (`@dcofficial`), Image Comics (`@ImageComics`), Dark Horse (`@DarkHorseComics`).

### 7.2 Zero-Quota Fetching Pipeline (`fetcher/clips_fetcher.dart`)
1. Fetch each enabled channel's public Atom RSS feed: `https://www.youtube.com/feeds/videos.xml?channel_id={CHANNEL_ID}` (zero API key, zero quota).
2. Filter entries for promotional shorts/trailers (keywords: `trailer`, `teaser`, `pv`, `official`, `announcement`, `#shorts`; reject videos longer than 240 seconds).
3. Resolve direct muxed/video stream URLs on-demand via `youtube_explode_dart` and play using `media_kit`. Cache resolved URLs in memory for 30 minutes.

---

## 8. Tab 3: Browse (Deterministic Flutter Extension Engine)

### 8.1 Extension Priority Tiers
1. **Primary:** Mihon Extensions (Android APKs from standard `index.min.json` repos).
2. **Secondary:** Mangayomi Extensions (Dart via `dart_eval`, JS via `flutter_qjs`).
3. **Tertiary:** Local Archives (`.cbz`, `.cbr`, `.epub`) & extensible adapter interface.

### 8.2 Unified Dart Contract (`fetcher/extension_source.dart`)
All extension runtimes must implement this exact abstract class:
```dart
abstract class ExtensionSource {
  String get id;
  String get name;
  String get lang;
  ExtensionType get type; // mihon, mangayomiDart, mangayomiJs, local

  Future<List<SeriesItem>> getPopular(int page);
  Future<List<SeriesItem>> getLatest(int page);
  Future<List<SeriesItem>> search(String query, int page, Map<String, dynamic> filters);
  Future<SeriesDetail> getDetails(String seriesUrl);
  Future<List<ChapterItem>> getChapters(String seriesUrl);
  Future<List<PageImage>> getPages(String chapterUrl);
}
```

### 8.3 Mihon Android Native Bridge (`android/.../mihon/`)
Do **not** attempt to parse DEX/APKs in Dart. Implement the proven Kotlin bridge:
1. **Channel Name:** `ripe.komico/mihon_bridge`.
2. **Methods:**
   * `listInstalledExtensions()` → Queries `PackageManager` for apps declaring feature `tachiyomi.extension` and metadata `tachiyomi.extension.class`. Returns JSON list of `{pkgName, name, lang, versionCode, className}`.
   * `callSource(pkgName, className, method, argsJson)` → Loads the extension's `HttpSource`/`CatalogueSource` via `PathClassLoader` (backed by a bundled Mihon `extension-lib` compatibility shim), executes on `Dispatchers.IO`, and returns serialized JSON.
   * `syncCookies(url, cookies)` → Writes cookies from `flutter_inappwebview` directly into the Kotlin OkHttp `SharedCookieJar`.
3. **Cloudflare Bypass Flow:** If `callSource` returns HTTP `403` / `503` (Cloudflare challenge), Flutter opens `flutter_inappwebview` to the target URL. Once the user passes the check, extract cookies via `CookieManager.instance().getCookies(url)`, push them via `syncCookies`, close the WebView, and automatically retry the failed call.

### 8.4 Mangayomi Script Runners
* **Dart:** Execute inside a background Isolate using `dart_eval`.
* **JavaScript:** Execute inside a background Isolate using `flutter_qjs`.

### 8.5 Browse Tab UI (3 Spacious Sub-Views)
1. **Sources:** Lists enabled extensions grouped by language + a top **Global Search** bar that queries all enabled sources concurrently and deduplicates results.
2. **Extensions:** Lists Installed, Update Available, and Available extensions parsed from added repositories (`index.min.json`).
   * Mihon **Install**: Downloads APK to cache and triggers Android `PackageInstaller`.
   * Mangayomi **Install**: Downloads script and registers immediately in Drift DB.
3. **Repositories:** Clean list of added repo URLs with **Add Repo**, **Toggle**, **Refresh**, and **Remove** actions.

---

## 9. Full-Screen Reader (`modules/reader/`)
* **Layouts:** Vertical Scroll (seamless webtoon stitching), Right-to-Left (Manga), Left-to-Right (Comics), Double-Page Spread (landscape/tablets).
* **On-Device Image Upscaling:** Real-time GPU fragment shader upscaling (`FragmentProgram` in Flutter) to sharpen low-res scans, toggleable globally or per series (`Off`, `Balanced`, `High`).
* **Controls:** Customizable 3x3 tap zones, volume-key navigation, smooth auto-scroll with speed slider, brightness override + warm night filter, automatic white/black border cropping, and silent background preloading of the next 3 chapters via `fetcher`.
* **Translucent HUD:** Center tap toggles minimal top bar (chapter title, page indicator) and bottom bar (chapter slider, layout switcher, upscaler toggle, quick reader settings).

---

## 10. Tab 4: Settings (`modules/settings/`, Internal: Controller)
Clean, spacious list with familiar everyday naming:
* **Account & Sync:** Linked Google Drive / GitHub Gist status, manual **Sync Now**, Android Passkey management, or **Link Account** (for Guests).
* **Appearance:** **UI Scale Slider** (`0.85x`–`1.35x`), accent color, glass blur intensity, Home section visibility.
* **Reader:** Default reading layout, upscaler quality, tap zones, preload count (`1–5`).
* **Extensions & Preferences:** Manage repositories, clear WebView cookies, edit **Like / Neutral / Dislike** content preferences.
* **Storage & Data:** Download directory, Wi-Fi-only toggle, auto-delete read chapters, cache clear, export/import `.komico` local backup.
* **About & Help:** App version, open-source licenses, and **"How Komico Works"** guide.
* **Build-Flavor Gating (`main.dart`):**
  * `BuildFlavor.release`: Only shows the sections above.
  * `BuildFlavor.beta` / `BuildFlavor.debug`: Unlocks a **Developer & Diagnostics** section with live Fetcher logs, Mihon bridge inspector, shader parameters, and Sentry test trigger.

---

## 11. Manager (`modules/manager/` — Hidden Background Engine)
* **No UI:** Runs strictly as background Riverpod providers/services.
* **Sync Engine:** Debounced automatic sync to Google Drive or GitHub Secret Gist whenever `library.json`, `history.json`, or `preferences.json` changes, using `updatedAt` timestamps for last-write-wins conflict resolution.
* **Download Queue:** Persistent Drift-backed queue with configurable concurrency, retry on network drop, and automatic storage limit enforcement.
* **Self-Healing & Telemetry:** Catches extension/UI errors gracefully, falls back to cached data or AniList metadata, and forwards anonymized crash logs to **Sentry** only if diagnostic permission is enabled.

---

## 12. Phased Build Plan for the AI Agent
Execute in this exact order and verify each phase compiles cleanly before moving to the next:

* **Phase 1 — Foundation & Theme:** Initialize Flutter project (`ripe.komico`), configure `BuildFlavor`, set up `drift` DB, implement the `#141414`/`#7E49B3`/`#3869F4` glassmorphic theme, global `uiScale` provider, and the 4-tab floating navigation bar.
* **Phase 2 — Auth, Sync & Onboarding:** Build the Login screen (with rotating radial glass strip animation, checkboxes, and `[?]` modal), Google Drive & GitHub Secret Gist sync adapters, Android Passkey bridge, and the 4-step Onboarding flow.
* **Phase 3 — Browse & Extension Engine:** Implement `ExtensionSource`, the Kotlin `MihonBridgePlugin` (`PathClassLoader` + `SharedCookieJar`), `flutter_inappwebview` Cloudflare handoff, Mangayomi `dart_eval`/`flutter_qjs` runners, and the 3 Browse sub-views.
* **Phase 4 — Fetcher, Deduplicator & Home:** Implement AniList GraphQL fallback, the 3-step `Deduplicator`, and the Home tab (Continue Reading, Library, Recommendations, Popular).
* **Phase 5 — Full-Screen Reader:** Build all 4 reading layouts, Flutter fragment shader upscaler, tap zones, auto-scroll, night filter, 3-chapter preloader, and minimal HUD.
* **Phase 6 — Clips `[Alpha]`:** Bundle `clips_channels.json`, implement Atom RSS + `youtube_explode_dart` + `media_kit` vertical player, and wire the **"Read Now"** bridge to Browse.
* **Phase 7 — Settings & Manager Hardening:** Build all Settings panels with Release vs. Beta/Debug gating, offline download queue, `.komico` backup/restore, and opt-in Sentry reporting.