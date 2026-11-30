# Komara (`ripe.komara`) — Complete Agent-Ready Engineering & UX Master Blueprint

**Document Role:** Authoritative, build-from-scratch technical, UX, and execution specification for AI coding agents and human developers. Follow this specification sequentially—do not invent unrequested features, do not introduce Node.js, and do not add paid or credit-card-gated infrastructure.  
**Brand Name:** Komara (*Koma* = Japanese for a comic panel + *-ara* = constellation/gathering)  
**Application ID:** `ripe.komara` (Debug: `ripe.komara.debug`, Play Store Clean Flavor: `ripe.komara.clean` — valid under [Android applicationId rules](https://developer.android.com/build/configure-app-module))  
**Core Stack:** Flutter (Dart, Impeller Engine) + Opt-In [`AnymeXExtensionRuntimeBridge`](https://github.com/RyanYuuki/AnymeXExtensionRuntimeBridge) + [Cloudflare Python Workers (GA)](https://blog.cloudflare.com/python-workers-ga/) + [Cloudflare D1](https://developers.cloudflare.com/d1/platform/pricing/) + User GitHub Gists  
**Operating Cost:** $0 Forever (Zero Credit Card, Zero Ads, Zero Node.js)  
**Primary Distribution:** GitHub Releases, [Obtainium](https://github.com/ImranR98/Obtainium), and IzzyOnDroid / F-Droid  

---

## 1. Agent Operating Contract & Non-Negotiable Constraints

Any coding agent building **Komara (`ripe.komara`)** must strictly enforce these 8 system invariants across every phase:

1. **Zero Node.js:** Do not add Node.js, Express, Next.js, or npm-based backend services. Edge backend logic is written in **pure Python** ([Cloudflare Python Workers GA](https://blog.cloudflare.com/python-workers-ga/)), and mobile client logic is **pure Flutter/Dart**.
2. **Permanent $0 & Zero Credit Card:** Never introduce services requiring a credit/debit card (no Cloudflare R2, no Oracle Cloud, no paid Firebase/Supabase tiers). Every external service must run permanently within verified free tiers.
3. **Zero Hand-Written Kotlin `tachiyomix` Stubs:** Do not write custom `eu.kanade.tachiyomi.*` Kotlin stub classes or manual `PathClassLoader` hacks. Wrap [`AnymeXExtensionRuntimeBridge`](https://github.com/RyanYuuki/AnymeXExtensionRuntimeBridge) behind a clean `ContentSource` Dart interface so extensions work across Android, iOS, and Desktop without ABI `VerifyError` breakage.
4. **Clean Default State (100% Opt-In Extensions):** Komara must ship with **zero pre-installed extension repositories**. The extension runtime (`setupRuntime()`) initializes only after a user explicitly enables extensions and adds a repository URL.
5. **Strict 4-Tab Top-Level Navigation:** Never add a 5th bottom navigation tab. Top-level tabs are permanently locked to **Home**, **Shelf**, **Browse**, and **Settings**.
6. **Offline-First & Zero Lock-In:** Every reading action, history log, bookmark, and library edit must commit to local Drift SQLite immediately (`<50ms`), never blocking on network calls. Users must be able to export 100% of their data at any time.
7. **Strict Incognito & Privacy Isolation:** When Incognito Mode is active, write zero rows to `reading_history`, push zero updates to AniList/MAL/Kitsu, and suspend all social writes and Gist syncs.
8. **Verification Before Advancing:** Every build step must compile cleanly (`flutter analyze`, `flutter test`, `flutter build apk --debug`) with zero unhandled exceptions before moving to the next step.

---

## 2. Brand Identity, Iconography & Visual Design System ("Editorial Ink")

Komara combines classic print anthology craft with modern [Material 3 Expressive](https://m3.material.io/blog/compose-material-3-is-stable) typography, color, and [spring motion physics](https://m3.material.io/styles/motion/overview/how-it-works).

### 2.1 App Icon & Splash Screen
- **Primary Adaptive Icon:** A clean geometric **"K"** formed from three interlocking comic panel frames arranged like a subtle constellation, with a sharp diagonal page-turn cut.
- **Icon Layers:** Provide separate foreground and background vectors for Android Adaptive Icons plus a flat Android 13+ Monochrome Themed Icon layer that adapts to Material You wallpapers.
- **Splash Screen:** Native Android 12+ SplashScreen API showing the centered monochrome Komara mark on the active surface color, resolving directly into the user's start tab with zero artificial delay.

### 2.2 Color System & Modes
- **Default Mode:** Android 12+ Dynamic Color (`dynamic_color` Flutter package) deriving tonal palettes from the user's wallpaper.
- **Fallback Signature Palette ("Komara Ink & Vermilion"):** Active on Android 11 or whenever Dynamic Color is toggled off:

| Token Name | Hex Value | Usage & Psychological Rationale |
| :--- | :--- | :--- |
| `surfaceObsidian` | `#111216` | Default Dark Mode canvas; prevents white-on-black text halation during 2–3 hour late-night reading binges |
| `onSurfaceSoft` | `#ECEAF0` | Primary dark-mode text; reduces eye glare while maintaining WCAG AA contrast (`>= 4.5:1`) |
| `surfaceAmoled` | `#000000` | Optional Pure Black OLED toggle in Appearance settings |
| `surfacePaper` | `#FAF8F5` | Warm archival light-mode canvas (replaces harsh sterile `#FFFFFF`) |
| `primaryVermilion` | `#D9483B` | Editorial hanko-stamp crimson; reserved strictly for 1 primary CTA per screen, active nav pill, and progress bars |
| `secondarySlate` | `#4E5D78` | Muted slate ink for secondary metadata badges, dividers, and inactive controls |
| `tertiaryAmber` | `#E09F3E` | Reserved exclusively for bookmarks, star ratings, and highlight badges |
| `incognitoTint` | `#2B2338` | Subtle muted plum top-bar tint when Incognito Mode is active so users never forget it is on |

- **Optional Cover-Derived Tonal Accent:** On the Series Detail screen, extract a muted seed color from the cover image (toggleable in Appearance) to gently tint hero containers while clamping text contrast strictly to WCAG AA (`>= 4.5:1`).

### 2.3 Typography, Spacing, Shapes & Motion Tokens

| Category | Token | Exact Specification |
| :--- | :--- | :--- |
| **Display & Headers** | `displayLarge`, `headlineMedium`, `titleLarge` | **Plus Jakarta Sans** (`w700` / `w800`), tight tracking (`-0.5` to `-0.2`) |
| **Body & Lists** | `bodyLarge`, `bodyMedium`, `labelMedium` | **Inter** (`w400` / `w500` / `w600`), comfortable `1.45` line-height for synopses |
| **Tabular Numerals** | `numericStyle` | `FontFeature.tabularFigures()` mandatory on all chapter numbers, unread badges, scores, and timestamps |
| **Spacing Grid** | `xs / sm / md / lg / xl` | `4dp / 8dp / 16dp / 24dp / 32dp` strict 8dp structural baseline |
| **Corner Radii** | `card / chip / sheet / pill` | `16dp` cover cards, `12dp` chips, `24dp` bottom sheets & dialogs, `999dp` pill buttons/FABs |
| **Touch Targets** | `minTouchTarget` | Minimum `48 x 48dp` for every clickable button, chapter row icon, and reader control |
| **Motion Physics** | `springSpatial / springEffects` | Physics-based `SpringSimulation` for sheets/FAB tucking, `Hero` shared-element cover transitions, Predictive Back support, and strict compliance with `MediaQuery.disableAnimations` plus an in-app Motion Speed toggle (`Normal`, `Fast`, `Reduced`) |
| **Haptics** | `scrub / confirm / error` | `HapticFeedback.selectionClick()` on reader seekbar ticks; `lightImpact()` on Shelf add / AniList sync; `heavyImpact()` on error/block |

---

## 3. UX Psychology & Anti-Bloat Guardrails

Every screen and component in Komara must satisfy these 8 research-backed principles from [Laws of UX](https://lawsofux.com/) and [UX Design Principles](https://myuxacademy.com/blog/ux-design-laws-principles/):

| UX Principle | Concrete Engineering Rule in Komara |
| :--- | :--- |
| **Jakob's Law** | Preserve familiar Android/iOS muscle memory: 4-tab bottom bar, top-bar Search & History, 3-column cover grid, swipe-back, bottom sheets for filters. |
| **Hick's Law** | Cap Home at 4 primary sections; consolidate all Shelf sort/filter controls into one scannable bottom sheet; keep Reader center-tap overlay to essential controls only. |
| **Fitts's Law** | Anchor high-frequency controls inside the lower thumb zone: Bottom Nav, Series Detail `"Resume Ch. X"` pill FAB, multi-select batch toolbar, and Reader seekbar. |
| **Zeigarnik Effect** | Home `"Continue Reading"` cards display thin vermilion progress bars and exact state (`Ch. 142 · 84%`) with a 1-tap Resume action to pull readers back naturally without nagging notifications. |
| **Doherty Threshold** | Keep all UI responses `< 400ms`: render local Drift SQLite cache immediately before refreshing network data, preload next pages/chapters, and run Flutter Impeller at 120fps. |
| **Von Restorff Effect** | Use `primaryVermilion` (or Dynamic Primary) sparingly—only on the single primary action per screen so the eye lands immediately on what to tap next. |
| **Tesler's Law** | Absorb technical complexity into silent smart defaults: auto-detect Webtoon vs. Manga mode, auto-match AniList IDs, auto-sample page-edge background colors, and auto-create `.nomedia`. |
| **Peak-End Rule** | Polish the entry (`Hero` cover zoom into Series Detail) and the ending (calm End-of-Chapter card: `"Finished Ch. 142 · Synced ✓ · 28 Comments · Pull up for Ch. 143"`). |

### 4-Question Anti-Bloat Gate (Apply Before Adding Any Feature or Setting)
1. Can the app infer this automatically instead of adding a manual toggle? *(Tesler's Law)*
2. Does it belong in a progressive-disclosure bottom sheet instead of a primary screen? *(Hick's Law)*
3. Does it keep the 4-tab architecture and `<400ms` perceived speed intact? *(Jakob's Law & Doherty Threshold)*
4. Does it directly improve reading, organizing, or community discovery? If not, exclude it.

---

## 4. Information Architecture, Routing & Screen-by-Screen Blueprint

### 4.1 Type-Safe `GoRouter` Route Map

| Route Path | Screen / Surface | Entry Point |
| :--- | :--- | :--- |
| `/onboarding` | 3-Step Skippable First-Run Onboarding | First launch only |
| `/home` | **Tab 1: Home Launchpad** | Bottom Nav |
| `/history` | Dedicated Chronological History Screen | Home top-bar History clock icon |
| `/shelf` | **Tab 2: Shelf (Library, Categories, Tags, Lists)** | Bottom Nav |
| `/browse` | **Tab 3: Browse (Sources, Extensions, Repos, Clips)** | Bottom Nav |
| `/settings` | **Tab 4: Settings Hub** | Bottom Nav |
| `/settings/:section` | Settings Sub-Screens (`general`, `appearance`, `shelf`, `reader`, `browse`, `downloads`, `privacy`, `data_sync`, `social`, `about`) | Settings Hub |
| `/work/:workKey` | Series Detail Screen (`Chapters` / `Discussion`) | Any cover card or `komara://work/...` |
| `/reader/:workKey/:unitId` | Immersive Full-Screen Dual-Engine Reader | Start/Resume FAB, Chapter row, History |
| `/downloads` | WorkManager / Background Download Queue | Shelf overflow or Settings -> Downloads |
| `/update-errors` | Failed Library Update Recovery Screen | Shelf update banner |
| `/migrate/:workKey` | Source Migration Wizard | Series Detail or Update Errors |
| `/webview` | Sandboxed In-App WebView (Cloudflare & Legal Logins) | Any Source / Extension / Error action |
| `/profile/:handle` | Social User Profile Sheet / Screen | Tapping any `@handle` |
| `/stack/:stackId` | Curated Recommendation Stack Screen | Browse, Profile, or `komara://stack/...` |

### 4.2 Detailed Screen Specifications

#### A. First-Run Onboarding (`/onboarding` — 30 Seconds, Always Skippable)
- **Step 1 (Theme):** Visual preview cards for Dynamic Color, Obsidian Dark, AMOLED Pure Black, and Warm Paper Light.
- **Step 2 (Trackers — Optional):** 1-tap connect for AniList or MyAnimeList with immediate 1-click import preview.
- **Step 3 (Content Setup — Optional):** Choose how to start: Pick a Local CBZ/PDF folder, Sign into a Legal Account (WEBTOON/MANGA Plus), or Enable Opt-In Extension Repositories later in Browse.

#### B. Home Tab (`/home`) & History Screen (`/history`)
- **Top App Bar:** Bold `"Komara"` wordmark (left); 3 icon buttons (right): Global Search, Incognito Mode toggle (turns app bar `incognitoTint` with a compact `"Incognito"` pill when active), and **History** clock icon.
- **Home Feed Sections (Scrollable `CustomScrollView`):**
  1. **Continue Reading:** Horizontal carousel of landscape/poster cards showing cover, title, `Ch. 142 · 84%`, thin `primaryVermilion` progress bar, and 1-tap Resume straight to the exact last page.
  2. **Latest Released:** 3-column grid of newly updated followed ongoing series with relative timestamp (`1h ago`) and unread pill badge.
  3. **Last Added:** Compact horizontal row of recently added Shelf entries.
  4. **Popular:** Trending sequential art from AniList + enabled sources.
  5. *(Optional, toggleable in Settings -> Social)* **Following Activity:** Compact horizontal strip of friends' recent reviews, ratings, and curated stacks.
- **History Screen (`/history`):** Sticky chronological headers (`Today`, `Yesterday`, `This Week`, `Older`), search bar, rows with cover thumbnail + title + chapter + exact timestamp + source badge + right-edge 1-tap Resume button, swipe-to-delete with Undo snackbar, and Clear All confirmation dialog.

#### C. Shelf Tab (`/shelf`)
- **Top Controls:** Horizontal scrollable Category / Tracker-Status pill bar + quick segmented switch (`Local` | `Synced`) + Search icon + single Filter/Sort Bottom Sheet icon.
- **Category, Tag & List Manager:** Create, rename, reorder, delete custom categories; multi-category assignment; default add category; per-category sort/filter state; optional **Hidden Categories** unlocked only via Biometric/PIN; custom local tags; and native tracker tabs (`Reading`, `Planning`, `Completed`, `Paused`, `Dropped`, `Repeating`).
- **Grid & Multi-Select Ergonomics:** Adjustable 2–4 column poster grid, List, or Compact views with top-left unread badge and bottom-right download indicator. Long-pressing any item opens a thumb-zone multi-select action bar (Assign Categories, Assign Tags, Mark Read/Unread, Download Unread, Update Metadata, Migrate, Remove).
- **Smart Background Updates:** Pull-to-refresh + scheduled background updater with smart skip rules (skip completed series, skip unread-capped series, Wi-Fi/charging constraints), rich chapter notifications with covers, and a dedicated **Update Errors** screen with 1-tap `Retry`, `Open in WebView`, or `Migrate`.

#### D. Browse Tab (`/browse`)
Four clean sub-tabs inside a single segmented header:
1. **Sources:** Pinned favorites at top, **Legal Account Sources** section (WEBTOON, MANGA Plus, VIZ, Tapas), **Local Vault** shortcut, Global Search across enabled sources, Saved Search filter chips, and Source Migration launcher.
2. **Extensions:** Empty-state opt-in prompt if runtime is not enabled yet; once enabled, shows `Installed`, `Available`, and `Updates` tabs grouped by backend (`Mangayomi`, `Aniyomi/Mihon`, `Kotatsu`, `Sora`) with language filter chips, NSFW toggle, install/update progress rings, and per-extension settings/WebView actions.
3. **Repos:** Add, edit, toggle, remove, and auto-refresh repository URLs (both Mangayomi `index.json` and Mihon/Aniyomi `index.min.json` formats) with trust confirmation, repo icon, extension count, and last-updated timestamp, plus an explicit **"Enable/Manage Extension Runtime"** card.
4. **Clips *(Optional, toggleable)*:** Clean vertical/grid discovery feed of official YouTube trailers and community-shared promotional edits (strictly official YouTube IFrame/oEmbed, zero scraping).

#### E. Series Detail Screen (`/work/:workKey`)
- **Hero Header:** Blurred cover backdrop fading into `surfaceObsidian` (or optional cover-derived tinted surface), `16dp` rounded cover (`Hero` tag), bold title, author/artist + medium badge (`Manhwa`, `Manga`, `Comic`), and a compact segmented switch (`Tracker Metadata` | `Source Metadata`) plus local Custom Metadata Edit option.
- **Quick Action Row:** Add to Shelf / Category picker, Tracker status sheet (AniList/MAL/Kitsu), Official "Where to Read" deep-links sheet, WebView button, and Migrate button.
- **Content Switch:** Clean 2-segment toggle: **`Chapters`** | **`Discussion`** (series-level spoiler-safe reviews, vibe/trope tags, and progress-weighted ratings).
- **Chapter List:** Sort (asc/desc), filter (`Unread`, `Downloaded`, `Bookmarked`), scanlator + upload date, subtle **Missing Chapter Gap** divider when numbers skip, right-edge circular download button, and multi-select batch toolbar (`Download`, `Mark Read/Unread`, `Mark Previous Read`, `Bookmark`, `Delete Downloads`).
- **Primary CTA:** Pill-shaped `"Resume Ch. 142"` FAB in lower-right thumb zone (auto-hides on scroll down, reappears on scroll up).

#### F. Settings Tab (`/settings`) & Elaborate Data/Sync Hub
Grouped Material 3 preference cards with live value subtitles:
- **General:** Start tab, date format, confirm exit, default Incognito behavior, language.
- **Appearance:** Dynamic Color, Theme (`Obsidian Dark`, `AMOLED Black`, `Warm Paper Light`, `System`), Cover-Derived Accent toggle, Motion Speed, Custom App Icon.
- **Shelf & Library:** Background update frequency, Wi-Fi/charging constraints, smart skip rules, default category, badge display.
- **Reader:** Default mode, smart auto-detection toggle, webtoon padding/auto-crop, tap zones, volume keys, color filters, preloading count, auto-mark-read threshold.
- **Browse & Extensions:** Repo manager shortcut, extension runtime status/rollback, NSFW toggle, auto-check extension updates.
- **Downloads:** Queue shortcut, concurrent source/page sliders (default 5 pages), Wi-Fi only, auto-download new chapters, Download Ahead count, auto-delete read, SAF folder & CBZ/raw format.
- **Privacy & Security:** Incognito Mode, Biometric/PIN App Lock (full app or hidden categories only), `FLAG_SECURE` screenshot block, DNS-over-HTTPS (Cloudflare/Google/AdGuard), Clear WebView cookies.
- **Data & Sync (Elaborate Hub):**
  - Connected Tracker cards (AniList, MAL, Kitsu) with rate-limit/sync health pills and 1-tap Import (Merge / Overwrite / Skip conflict resolver).
  - **Granular Local-Only vs. Synced Policy Matrix:** Per-field switches deciding whether each data type stays **Local-Only**, syncs to **Trackers**, or publishes to **Social Profile** (`Chapter Progress`, `Reading Status`, `Personal Scores`, `Custom Categories & Tags`, `Start/Finish Dates`, `Private Notes`, `Reading History`).
  - **Universal Import/Export:** Export `.tachibk` (protobuf+gzip) or structured `komara_backup.zip` (JSON + settings + repo URLs); Import from Komara, Mihon `.tachibk`, Kotatsu, MAL XML, AniList, Kenmei CSV, and League of Comic Geeks CSV with selective restore checkboxes.
  - **Auto-Backup Scheduler & Storage Maintenance:** Daily/weekly auto-backup to SAF folder with max retention, plus Cache, Orphaned Downloads, and SQLite `VACUUM` tools.
- **Social Controls:** Master toggle to **hide all social UI** completely, `@handle` account & GitHub Gist vault status, default spoiler blur setting, personal Mute List.
- **About:** App version, open-source licenses, legal safe-harbor disclaimer, and Crash Log exporter.

---

## 5. Content Engine Specification (Opt-In Extensions + Legal Sources + Local Vault)

### 5.1 Unified Dart `ContentSource` Contract
Every source—whether Mangayomi JS/Dart, Aniyomi/Mihon via bridge, Legal Account WebView, or Local CBZ Vault—must implement one clean Dart interface inside `lib/core/extensions/content_source.dart`:

```dart
abstract class ContentSource {
  String get id;
  String get name;
  String get lang;
  SourceOrigin get origin; // bridgeMangayomi, bridgeAniyomi, bridgeKotatsu, legalWeb, localVault
  bool get supportsLatest;
  bool get isNsfw;

  Future<WorkPage> getPopular(int page);
  Future<WorkPage> getLatestUpdates(int page);
  Future<WorkPage> search(String query, int page, List<SourceFilter> filters);
  Future<WorkDetail> getWorkDetail(String workUrl);
  Future<List<UnitItem>> getUnitList(String workUrl);
  Future<List<ReaderPage>> getPageList(String unitUrl);
  Map<String, String> getImageHeaders(String imageUrl);
}
```

### 5.2 Opt-In Extension Runtime ([`AnymeXExtensionRuntimeBridge`](https://github.com/RyanYuuki/AnymeXExtensionRuntimeBridge))
- **Why This Approach:** Eliminates manual maintenance of Kotlin `tachiyomix` stubs, `RxJava 1`, `Injekt`, and R8 ABI breakages while supporting **Mangayomi** (JS/Dart), **Aniyomi/Mihon** (`.apk`/`.jar`), **Kotatsu** (`kotatsu-parsers`), and **Sora** across Android, iOS, and Desktop under one Dart API.
- **Strict Opt-In Lifecycle:**
  1. App launches with `extensionsEnabled = false`. Zero bridge binaries or repos run.
  2. When the user taps **"Enable Extension Support"** in Browse -> Repos, Komara calls `AnymeXExtensionBridge.init(projectName: 'Komara', getDirectory: ...)` and `AnymeXRuntimeBridge.setupRuntime()`.
  3. Users paste any Mangayomi `index.json` or Mihon/Aniyomi `index.min.json` repository URL (e.g., [keiyoushi/extensions](https://github.com/keiyoushi/extensions)-compatible repos) and install individual sources on demand.
- **Required Android Build Config (`android/app/build.gradle.kts`):**
  - Add `packaging { resources { excludes += "META-INF/versions/9/OSGI-INF/MANIFEST.MF" } }` per [bridge setup requirements](https://github.com/RyanYuuki/AnymeXExtensionRuntimeBridge).
  - Configure two product flavors: `github` (includes `REQUEST_INSTALL_PACKAGES`, `REQUEST_DELETE_PACKAGES`, `QUERY_ALL_PACKAGES` for full extension support) and `playstore` (omits those permissions and disables the extension bridge at compile time).
  - Forward every `ReaderPage.headers` map (`Referer`, `User-Agent`, `Cookie`) directly into Komara's Flutter image loader and download worker so hotlink-protected sources never return HTTP 403.

### 5.3 Legal Account & Cookie-Based WebView Sources
- Implement `AuthenticatedWebSource` using `flutter_inappwebview` + `flutter_secure_storage`.
- Supported launch adapters: **WEBTOON**, **MANGA Plus**, **VIZ / Shonen Jump**, **Tapas**, and **GlobalComix** (plus generic official deep-links for DRM-locked apps like Marvel Unlimited / Kindle).
- **Security Rule:** User session cookies are encrypted on-device with Android Keystore / iOS Keychain and are **never** included in backups, Gist vaults, or logs.

### 5.4 Local Vault (BYOC)
- Reads `.cbz`, `.cbr`, `.zip`, `.epub`, `.pdf`, and raw image folders from a user-selected SAF directory.
- Parses `ComicInfo.xml` (`Title`, `Series`, `Number`, `Volume`, `Writer`, `Penciller`, `Summary`, `Genre`) and writes a `.nomedia` file inside the vault root automatically.

---

## 6. Dual-Engine Reader & Offline Download Architecture

### 6.1 Reader State Machine & Rendering Pipeline
- **Modes:** `webtoon` (gapless vertical continuous strip with optional side padding & automatic white/black border cropping), `continuousVertical`, `ltr` (Western Comics/print manhwa), `rtl` (Manga), and `doublePageSpread` (landscape/tablet auto-split wide spreads and auto-stitch paired single pages).
- **Smart Auto-Detection (Tesler's Law):** Inspect the first 3 decoded pages' aspect ratios (`height / width > 2.2`) plus medium metadata (`MANHWA` / `WEBTOON`) -> auto-select `webtoon`; for `MANGA` -> auto-select `rtl`; for `WESTERN_COMIC` -> auto-select `ltr`. Always persist manual per-series overrides.
- **Tiled Decoding (Zero OOM):** For tall webtoon images (`height > 4096px`), slice/tile into GPU-friendly textures on a background Isolate so 100+ slice chapters stay smooth at 120fps on 3 GB RAM devices.
- **Gesture Disambiguation:** Disable horizontal page swipes in `webtoon` mode; tune `InteractiveViewer` / custom gesture recognizer so quick vertical flings never fight pinch-zoom or double-tap zoom.
- **Visual Comfort:**
  - **Smart Page-Edge Background:** Sample edge pixels of each page on a background Isolate and animate the canvas margin color smoothly (`200ms`) so dark-adapted eyes never get hit by white flashes.
  - **GPU Color Filters (`ColorFiltered`):** Adjustable Warm Amber tint, software dimming below system minimum, Contrast boost, E-Ink High-Contrast Grayscale, and Invert.
- **Tap Zones & Controls:** Configurable presets (`L-Shaped`, `Kindlish`, `Edge`, `Left/Right/Center`, `Disabled`), hardware volume-key page turns, floating frosted top/bottom pills on center tap, haptic seekbar, quick chapter drawer, save/share panel, keep screen on, and notch/cutout insets.
- **End-of-Chapter Transition Card (Peak-End Rule):** Rendered naturally at the bottom of the final page: `"Finished Ch. 142 · Synced to AniList ✓ · 28 Comments · Pull up for Ch. 143"`.

### 6.2 Offline Download Queue & Download Ahead
- Persistent `download_tasks` table in Drift SQLite driven by a background worker (`workmanager` / foreground service on Android).
- Supports Pause, Resume, Cancel, Drag-to-Reorder, configurable concurrent sources & pages (default 5 concurrent pages), Wi-Fi-only constraint, unique hash filename disambiguation for duplicate chapter names, auto-download new chapters on library update, **Download Ahead** (auto-download next `X` unread chapters while reading), auto-delete read chapters, and SAF storage outputting `.cbz` archives or raw image folders.

---

## 7. Local Database Schema (Drift SQLite + FTS5)

All local data lives in Drift SQLite (`lib/core/database/komara_db.dart`) with FTS5 full-text search across titles, aliases, and authors:

| Table Name | Primary Key & Key Columns | Purpose |
| :--- | :--- | :--- |
| `works` | `work_key` (PK), `title`, `alt_titles_json`, `medium`, `status`, `cover_url`, `banner_url`, `synopsis`, `author`, `artist`, `genres_json`, `vibe_tags_json`, `source_id`, `source_url`, `metadata_mode` (`tracker`/`source`), `custom_overrides_json`, `added_at`, `updated_at` | Unified cross-medium catalog (Manga, Manhwa, Webtoon, Western Comic) |
| `external_ids` | `(work_key, provider)` (PK), `external_id`, `remote_status`, `remote_progress`, `remote_score`, `last_synced_at` | Maps each work to AniList, MAL, Kitsu, MangaDex, ComicVine, ISBN |
| `units` | `unit_id` (PK), `work_key` (FK), `unit_type` (`chapter`/`episode`/`issue`), `unit_num`, `volume_num`, `title`, `scanlator`, `url`, `uploaded_at`, `is_read`, `last_page_read`, `total_pages`, `is_bookmarked`, `is_downloaded`, `local_path` | Chapters, episodes, or comic issues with exact resume state |
| `categories` | `category_id` (PK), `name`, `sort_order`, `is_hidden`, `sort_mode`, `filter_flags` | Custom Shelf categories (including biometric-locked hidden categories) |
| `work_categories` | `(work_key, category_id)` (PK) | Many-to-many Shelf categorization |
| `reading_history` | `history_id` (PK), `work_key`, `unit_id`, `read_at`, `pages_read` | Chronological History screen (never written in Incognito) |
| `download_tasks` | `task_id` (PK), `work_key`, `unit_id`, `status`, `progress`, `queue_order`, `error_msg` | Persistent resumable download queue |
| `sync_policy` | `field_key` (PK), `local_only` (bool), `sync_trackers` (bool), `publish_social` (bool) | Granular Local vs. Synced Policy Matrix |
| `mutation_queue` | `mutation_id` (PK), `target` (`anilist`/`mal`/`social`/`gist`), `payload_json`, `retry_after`, `attempts` | Offline-first retry queue respecting API rate limits |
| `repo_stores` | `repo_url` (PK), `name`, `format` (`mangayomi`/`mihon`/`kotatsu`), `enabled`, `trusted`, `last_refreshed_at` | User-added extension repositories |

---

## 8. Multi-Tracker Connectors & Universal Import/Export

### 8.1 Tracker Adapters
- **[AniList GraphQL v2](https://anilist.gitbook.io/anilist-apiv2-docs/docs/guide/rate-limiting):** OAuth2 PKCE login; rate-limit-aware Dio interceptor reading `X-RateLimit-Remaining` and `Retry-After` (automatically throttling for both standard 90 req/min and degraded 30 req/min periods), batching metadata queries, caching in Drift with 24h TTL, and queuing offline writes in `mutation_queue`.
- **[MyAnimeList API v2](https://publicapis.io/myanimelist-api) + [Jikan](https://jikan.moe/):** Official OAuth2 PKCE for 2-way list updates; Jikan for unauthenticated metadata fallback.
- **[MangaDex API](https://publicapi.dev/manga-dex-api), Kitsu & MangaUpdates:** Free multilingual metadata, cover art, and secondary tracker sync.
- **[ComicVine API](https://comicvine.gamespot.com/api/) / OpenLibrary:** Western Comics runs, issues, creators, and ISBN lookups cached locally so Western comic pull-lists work seamlessly alongside manga and manhwa.

### 8.2 Universal 1-Click Migration & Backup Engine
- **Supported Imports:** Komara `.zip` (JSON), Mihon/Tachiyomi `.tachibk` (protobuf+gzip), Kotatsu backup, AniList account pull, MAL `.xml`, Kenmei `.csv`, and League of Comic Geeks `.csv`.
- **Conflict Resolution:** Every import presents `Merge (keep highest chapter)`, `Overwrite Local`, or `Skip Existing`, plus selective checkboxes (`Library`, `Categories & Tags`, `History`, `Tracker Links`, `Repo URLs`, `Settings`).

---

## 9. Zero-Cost, Zero-Card, Zero-Node.js Social Backend Specification

### 9.1 Verified Free-Tier Architecture ("Edge-Indexed Sovereign Vault")
- **Edge Compute:** [Cloudflare Python Workers (GA)](https://blog.cloudflare.com/python-workers-ga/) — **100,000 req/day, 10 ms CPU, 128 MB RAM, no credit card** ([Workers Limits](https://developers.cloudflare.com/workers/platform/limits/)). Written in pure Python (`src/entry.py`) with zero Node.js runtime.
- **Indexed Database:** [Cloudflare D1 Free Tier](https://developers.cloudflare.com/d1/platform/pricing/) — **5M rows read/day, 100k rows written/day, 5 GB total storage (10 × 500 MB DBs), 7-day Time Travel backups, no credit card** ([D1 Limits](https://developers.cloudflare.com/d1/platform/limits/)).
- **Mandatory Sept 2026 Hard-Limit Protections** ([Cloudflare Changelog](https://developers.cloudflare.com/changelog/post/2026-09-01-d1-free-tier-limit-enforcement/)):
  1. Every `GET` endpoint caches responses in Cloudflare's `caches.default` for `30–60s` (`s-maxage=60`).
  2. Every SQL query uses a composite B-tree index + cursor pagination (`LIMIT 25`, zero `OFFSET`, verified via `EXPLAIN QUERY PLAN`).
  3. Shard comment tables across `db_comments_0..8` by `work_key` hash as storage grows.
  4. If daily write quota nears 85%, auto-extend edge cache TTL to `300s` and queue client writes locally until 00:00 UTC reset.
- **User Personal Vault:** Authenticated users store `komara_social_vault.json` in their own **GitHub Gist** (5,000 req/hr per OAuth user, synced in debounced 60s batches).
- **Daily Open-Source Snapshot:** A public GitHub repo (`komara-social-hub`) runs a daily GitHub Action (`wrangler d1 export`) publishing an anonymized SQL dump so the community can fork the social graph anytime.

### 9.2 Native Dart Cryptography & 3-Tier Identity
- **Tier 0 — Guest (Zero Login):** Read all public chapter comments, stacks, and profiles immediately.
- **Tier 1 — Tracker Reader:** Connect AniList/MAL/Kitsu; read-only social access.
- **Tier 2 — Sovereign `@handle`:** Complete GitHub OAuth Device Flow -> Flutter generates a native **Ed25519** keypair (`cryptography` package), stores the private key in Android Keystore / iOS Keychain, encrypts a recovery copy with **AES-256-GCM** (key derived via PBKDF2-HMAC-SHA256, 250,000 iterations) inside `komara_social_vault.json` on GitHub Gist, and registers `@handle` in D1. Every write payload (`handle|work_key|unit_num|body|timestamp`) is signed on-device and verified in Python Worker via `crypto.subtle.verify` before D1 insertion.

### 9.3 Cloudflare D1 SQL Schema (`edge-python/schema.sql`)
```sql
CREATE TABLE IF NOT EXISTS users (
  handle TEXT PRIMARY KEY,              -- ^[a-z0-9_]{3,20}$
  pub_key TEXT NOT NULL UNIQUE,         -- base64 Ed25519 public key
  gist_id TEXT NOT NULL,
  github_user TEXT NOT NULL,
  bio TEXT DEFAULT '',                  -- max 160 chars
  created_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS comments (
  id TEXT PRIMARY KEY,                  -- ULID for cursor pagination
  work_key TEXT NOT NULL,               -- e.g. 'al:105398' or 'cv:4050-1234'
  unit_num REAL DEFAULT NULL,           -- NULL = series review; number = chapter-locked
  author_handle TEXT NOT NULL,
  reply_to TEXT DEFAULT NULL,
  body TEXT NOT NULL,                   -- max 2000 chars
  has_spoiler INTEGER DEFAULT 0,
  author_progress REAL DEFAULT NULL,    -- verified chapter count for anti-review-bomb context
  like_count INTEGER DEFAULT 0,
  signature TEXT NOT NULL,
  created_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_comments_thread
  ON comments(work_key, unit_num, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_comments_author
  ON comments(author_handle, created_at DESC);

CREATE TABLE IF NOT EXISTS likes (
  target_id TEXT NOT NULL,
  author_handle TEXT NOT NULL,
  signature TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  PRIMARY KEY (target_id, author_handle)
);

CREATE TABLE IF NOT EXISTS stacks (
  id TEXT PRIMARY KEY,
  author_handle TEXT NOT NULL,
  title TEXT NOT NULL,                  -- max 80 chars
  description TEXT DEFAULT '',          -- max 300 chars
  items_json TEXT NOT NULL,             -- JSON array of {work_key, note}
  like_count INTEGER DEFAULT 0,
  signature TEXT NOT NULL,
  created_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_stacks_recent ON stacks(created_at DESC);

CREATE TABLE IF NOT EXISTS clips (
  id TEXT PRIMARY KEY,
  work_key TEXT NOT NULL,
  author_handle TEXT NOT NULL,
  youtube_id TEXT NOT NULL,             -- strict regex: ^[a-zA-Z0-9_-]{11}$
  title TEXT NOT NULL,
  signature TEXT NOT NULL,
  created_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_clips_recent ON clips(created_at DESC);

CREATE TABLE IF NOT EXISTS moderation (
  target_type TEXT NOT NULL,            -- 'handle' | 'gist' | 'comment' | 'stack' | 'clip'
  target_id TEXT NOT NULL,
  reason TEXT DEFAULT 'spam',
  created_at INTEGER NOT NULL,
  PRIMARY KEY (target_type, target_id)
);
```

### 9.4 Python Cloudflare Worker REST API Contract (`edge-python/src/entry.py`)

| Endpoint | Method | Caching / Auth | Behavior |
| :--- | :--- | :--- | :--- |
| `/v1/comments` | `GET` | Edge Cache `60s`, Public | Query params: `work_key`, optional `unit_num`, `cursor`, `limit<=25`. Filters out moderated handles/IDs. |
| `/v1/comments` | `POST` | Ed25519 Signature Required | Validates payload length, rate limit (10/min), moderation blocklist, verifies signature, inserts into D1. |
| `/v1/likes` | `POST` | Ed25519 Signature Required | Idempotent toggle in `likes` + updates `like_count` in a single D1 `batch()`. |
| `/v1/users/register` | `POST` | Ed25519 + Gist Ownership Check | Verifies handle regex, confirms Gist exists & contains matching `pub_key`, inserts into `users`. |
| `/v1/users/:handle` | `GET` | Edge Cache `120s`, Public | Returns handle profile, `gist_id`, recent stacks, and comment count. |
| `/v1/stacks` | `GET` / `POST` | `GET` Cache `60s` / `POST` Signed | Lists recent curated stacks or publishes a new signed stack. |
| `/v1/clips` | `GET` / `POST` | `GET` Cache `120s` / `POST` Signed | Strict 11-char YouTube ID validation only (zero external arbitrary links). |

---

## 10. Catchy, Fun & Cross-App Adaptability Specifications

- **Shareable Visual Recommendation Stacks (Phase 4):** Render any curated Stack onto an offscreen Flutter `RepaintBoundary` as a crisp **9:16 vertical PNG card** (cover mosaic, bold Plus Jakarta Sans title, top 5 picks, subtle `"Made with Komara"` badge + deep-link) ready for 1-tap sharing to Instagram Stories, WhatsApp Status, and X.
- **Offline Taste-Match Compatibility (`%`):** Given two public rating maps `{work_key: score}`, compute cosine similarity + shared top-3 favorites locally in Dart (`<50ms`), displaying `"92% Taste Match"` on Profile sheets.
- **Reading DNA & "Year in Wrapped":** 100% offline-computed visual stats cards from local `reading_history` and `works` (total chapters, binge streaks without toxic guilt, top tropes/genres, reading time heatmap) with 1-tap image export.
- **Vibe & Trope Tags + 4-Axis Ratings:** Tag series with community vibes (`Regression`, `Murim`, `Slow Burn`, `Earned Growth`, `Found Family`) and optional 4-axis rubrics (`Story`, `Art`, `Pacing`, `Characters`).
- **Buddy-Read Clubs (Phase 5):** Private or public clubs defined by `(work_key, weekly_checkpoint_unit)`. Club discussion threads unlock dynamically as each member logs up to the checkpoint—optionally paired with pure Dart Nostr WebSockets (`dart_nostr`) for `<1s` live club chat.
- **Universal Deep-Link Bus (`komara://`):** Register Android App Links / custom scheme for `komara://work/<work_key>`, `komara://stack/<stack_id>`, `komara://profile/<handle>`, and `komara://add-repo?url=<encoded_url>`.

---

## 11. Exact Monorepo Directory Structure & Core Packages

```text
komara/
├── app/                                 # Flutter application (applicationId: ripe.komara)
│   ├── pubspec.yaml
│   ├── lib/
│   │   ├── main.dart
│   │   ├── app.dart                     # MaterialApp.router, DynamicColorBuilder, ThemeMode
│   │   ├── core/
│   │   │   ├── theme/                   # komara_theme.dart, color_tokens.dart, typography.dart
│   │   │   ├── router/                  # app_router.dart (GoRouter + 4-tab StatefulShellRoute)
│   │   │   ├── database/                # komara_db.dart (Drift + FTS5 tables & DAOs)
│   │   │   ├── network/                 # dio_client.dart, doh_resolver.dart, rate_limit_interceptor.dart
│   │   │   ├── extensions/              # content_source.dart, bridge_adapter.dart (AnymeXExtensionRuntimeBridge)
│   │   │   ├── legal_sources/           # authenticated_web_source.dart, secure_cookie_vault.dart
│   │   │   ├── local_vault/             # saf_local_source.dart, comic_info_parser.dart
│   │   │   ├── trackers/                # anilist_client.dart, mal_pkce_client.dart, comicvine_client.dart
│   │   │   ├── social_crypto/           # ed25519_signer.dart, gist_vault_service.dart
│   │   │   └── backup/                  # tachibk_codec.dart, komara_backup_service.dart, csv_importers.dart
│   │   └── features/
│   │       ├── onboarding/
│   │       ├── home/                    # home_screen.dart, history_screen.dart
│   │       ├── shelf/                   # shelf_screen.dart, category_manager.dart, update_errors_screen.dart
│   │       ├── browse/                  # browse_screen.dart, extensions_view.dart, repos_view.dart, clips_view.dart
│   │       ├── detail/                  # work_detail_screen.dart, migration_wizard.dart
│   │       ├── reader/                  # reader_screen.dart, tiled_webtoon_view.dart, spread_view.dart, color_filter.dart
│   │       ├── downloads/               # download_queue_screen.dart, download_worker.dart
│   │       ├── social/                  # chapter_comments_sheet.dart, stacks_screen.dart, profile_sheet.dart, clubs_screen.dart
│   │       └── settings/                # settings_screen.dart, data_sync_matrix_screen.dart, privacy_screen.dart
│   └── android/app/
│       └── build.gradle.kts             # applicationId "ripe.komara", flavors (github, playstore), OSGI exclude
├── edge-python/                         # Zero-Node.js Cloudflare Python Worker + D1
│   ├── wrangler.toml
│   ├── schema.sql
│   └── src/entry.py
└── .github/workflows/
    ├── build-komara-apk.yml             # CI: analyze, test, build github + playstore APKs
    └── daily-d1-snapshot.yml            # Daily anonymized open-source D1 export
```

### Core Flutter Dependencies (`app/pubspec.yaml`)
- **State & Routing:** `flutter_riverpod`, `riverpod_annotation`, `go_router`
- **Design & Media:** `dynamic_color`, `google_fonts` (or bundled Plus Jakarta Sans + Inter `.ttf`), `cached_network_image`, `photo_view` / custom tiled decoder, `palette_generator`
- **Storage & Backup:** `drift`, `sqlite3_flutter_libs`, `path_provider`, `flutter_secure_storage`, `archive` (CBZ/ZIP), `xml` (`ComicInfo.xml` & MAL XML), `protobuf` (`.tachibk`)
- **Network & WebView:** `dio`, `flutter_inappwebview`, `url_launcher`, `workmanager`
- **Security & Crypto:** `cryptography` (native Ed25519 + AES-256-GCM + PBKDF2), `local_auth` (Biometric/PIN lock)
- **Opt-In Extensions:** `anymex_extension_runtime_bridge` (from [GitHub](https://github.com/RyanYuuki/AnymeXExtensionRuntimeBridge), wired behind `ContentSource`)

---

## 12. Step-by-Step Build Execution Plan (Atomic Agent Tasks)

Execute these phases in strict numerical order. Do not start the next phase until every verification check in the current phase passes.

### Phase 1: Core Flutter UI/UX, Dual-Engine Reader, Opt-In Extensions & Legal Sources
- **Step 1.1 — Project Bootstrap & Design System:** Initialize Flutter project with `applicationId = "ripe.komara"`, `github`/`playstore` flavors, OSGI manifest exclusion, `komara_theme.dart` ("Editorial Ink" + Dynamic Color), bundled Plus Jakarta Sans + Inter fonts, adaptive "K" icon, and `StatefulShellRoute` 4-tab `NavigationBar` (`Home`, `Shelf`, `Browse`, `Settings`).
- **Step 1.2 — Drift SQLite Core & Local Vault:** Implement all Drift tables (`works`, `units`, `categories`, `work_categories`, `reading_history`, `download_tasks`, `sync_policy`, `repo_stores`) with FTS5 search. Build `SafLocalSource` (CBZ/CBR/ZIP/EPUB/PDF/folders + `ComicInfo.xml` + `.nomedia`) so you can test the entire UI & Reader immediately offline.
- **Step 1.3 — Specialized Dual-Engine Reader:** Build `ReaderScreen` with Webtoon tiled vertical strip (auto-crop borders, gapless), Continuous Vertical, LTR, RTL, Landscape Double-Page Spread, smart auto-detection, smart page-edge background sampling, GPU color filters, tap-zone presets, volume-key turns, haptic seekbar, quick chapter drawer, next-chapter preloading, and strict Incognito exclusion.
- **Step 1.4 — Home, History, Shelf & Downloads:** Build Home (4 sections + top-bar Global Search, Incognito, History launch), Chronological History screen, Shelf (custom/hidden biometric categories, tags, grid/list/compact views, multi-select toolbar, smart background updates + Update Errors screen), and WorkManager Download Queue + Download Ahead.
- **Step 1.5 — Opt-In Extension Runtime & Legal Sources:** Wrap `AnymeXExtensionRuntimeBridge` behind `ContentSource` (disabled by default until user opts in via Browse -> Repos), build Browse (`Sources`, `Extensions`, `Repos`), Source Migration wizard, HTTP header forwarding for chapter images, and `AuthenticatedWebSource` (encrypted-cookie `flutter_inappwebview` for WEBTOON/MANGA Plus/VIZ/Tapas + official deep-links).
- **Phase 1 QA Gate:** `flutter analyze` & `flutter test` pass; Local CBZ + Mangayomi repo + Mihon/Aniyomi repo all load and render pages with zero HTTP 403 or `VerifyError`; 100-slice Webtoon scrolls at 120fps without OOM; Incognito writes zero history rows.

### Phase 2: Multi-Tracker Connectors, Cross-Medium Taxonomy & Universal Backups
- **Step 2.1 — AniList GraphQL v2 Client:** Implement OAuth2 PKCE login, rate-limit-aware Dio interceptor (`X-RateLimit-Remaining` / `Retry-After` handling 30–90 req/min), auto/manual title matching, per-series Tracker/Source metadata toggle, and offline `mutation_queue`.
- **Step 2.2 — Secondary Trackers & Western Comics:** Add MyAnimeList API v2 PKCE + Jikan, Kitsu, MangaDex Metadata, and ComicVine/OpenLibrary adapters mapped to the unified `works` + `external_ids` + `units` schema.
- **Step 2.3 — Data & Sync Policy Matrix & Universal Importers:** Build Settings -> Data & Sync with per-field Local-Only/Tracker/Social switches, `.tachibk` + `komara_backup.zip` + MAL XML + Kenmei/Comic Geeks CSV importers/exporters with selective restore checkboxes, and Auto-Backup scheduler.
- **Phase 2 QA Gate:** Simulated AniList HTTP 429 backs off and retries cleanly; full export -> wipe -> selective restore passes 100% lossless round-trip test.

### Phase 3: Community Beta ($0 Python Edge + Native Crypto + Gist Vault)
- **Step 3.1 — Deploy Python Cloudflare Worker & D1:** Write `edge-python/schema.sql` and `edge-python/src/entry.py` (with `caches.default`, composite B-tree index queries, Ed25519 signature verification, rate limits, moderation check), deploy via Cloudflare Dashboard or CI with zero Node.js, and verify `EXPLAIN QUERY PLAN` uses indexes on every query.
- **Step 3.2 — Native Dart Crypto & GitHub Gist Vault:** Implement `Ed25519Signer` (Keystore/Keychain), AES-256-GCM passphrase vault backup, GitHub OAuth Device Flow screen, `@handle` registration, and debounced 60s Gist vault sync.
- **Step 3.3 — Spoiler-Locked Discussions & Moderation:** Build Reader End-of-Chapter Comment Bottom Sheet (`work_key + unit_num`), Series Detail `Discussion` tab, optimistic likes, nested replies, tap-to-reveal spoiler blur, client Mute List, and Settings -> Social master hide toggle.
- **Phase 3 QA Gate:** Thread loads in `<150ms` via 1 cached HTTP call; forged signature returns HTTP 403; Incognito suspends all social writes.

### Phase 4: Catchy, Fun & Viral Growth Features
- **Step 4.1 — Shareable Visual Recommendation Stacks:** Build Stack creator/viewer + offscreen `RepaintBoundary` 9:16 PNG card exporter for Instagram Stories, WhatsApp Status, and X.
- **Step 4.2 — Taste Match, Reading DNA & Vibe Tags:** Implement offline cosine Taste-Match `%` on Profile sheets, offline Reading DNA / "Year in Wrapped" shareable cards, community Vibe/Trope Tags, 4-axis ratings, and Custom App Icons.
- **Phase 4 QA Gate:** 9:16 share card renders crisp at 1080×1920; Taste Match computes in `<50ms` offline.

### Phase 5: Solidified Social Platform & Cross-App Adaptability
- **Step 5.1 — Buddy-Read Clubs & Deep Links:** Implement checkpoint-locked Buddy-Read Clubs (optional pure Dart Nostr WebSockets for live chat), `komara://` deep-link intent routing, and 1-tap `komara://add-repo` handling.
- **Step 5.2 — Open Mirror & Community Wiki:** Enable daily GitHub Action anonymized D1 snapshot export and community metadata PR workflow for missing manhwa/indie titles.
- **Phase 5 QA Gate:** Mihon/AniList/MAL user migrates into Komara in `<60s`; zero D1 full-table scans under load.

### Phase 6: Future Advancements
- **Step 6.1 — Indie Creator Canvas & Cross-Platform Builds:** Add self-publishing workflow for indie creators (100% IP retention, Human-Verified Creator provenance badges, optional Patreon/Ko-fi/UPI support links) and ship macOS/Windows/Linux/iOS builds using the cross-platform Flutter + bridge stack.

---

## 13. Legal Safe-Harbor, Privacy & Distribution Playbook

- **Strict Safe Harbor:** Komara is an open-source reader, metadata organizer, and community tracker. It **never hosts, bundles, or redistributes copyrighted chapters** or third-party extensions, and ships with zero pre-installed repos.
- **Distribution:** Primary release via **GitHub Releases + [Obtainium](https://github.com/ImranR98/Obtainium)** (`github` flavor) and **IzzyOnDroid / F-Droid**. Optional `playstore` flavor compiles cleanly without extension bridge permissions for Google Play Store compliance.
- **Zero Tracking:** Zero third-party analytics SDKs, zero ads, encrypted local cookie vault, and 1-tap complete hide toggle for all social features.

---

## 14. Zero-Line-Break Kickoff Prompt for `agy` (Phase 1 Execution)

Paste this single unbroken line into `agy` alongside `KOMARA_MASTER_BLUEPRINT.md` to start building **Phase 1** immediately:

```text
Read KOMARA_MASTER_BLUEPRINT.md completely and execute Phase 1 (Steps 1.1 through 1.5) to build Komara (applicationId "ripe.komara", debug applicationIdSuffix ".debug", flavors "github" and "playstore") from scratch in Flutter (Dart, Impeller enabled) using Riverpod, Drift SQLite with FTS5, GoRouter, Dio, flutter_inappwebview, flutter_secure_storage, local_auth, and workmanager, with zero Node.js dependencies and zero hand-written Kotlin tachiyomix stubs. Follow every token and invariant in the blueprint: implement Material 3 Expressive ("Komara Ink & Vermilion" fallback palette: Obsidian #111216, Soft Text #ECEAF0, AMOLED #000000, Warm Paper #FAF8F5, Vermilion #D9483B, Slate Ink #4E5D78, Amber #E09F3E, Plus Jakarta Sans Bold + Inter + tabular numerals, Dynamic Color, adaptive "K" icon) and strict 4-tab NavigationBar (Home with Global Search, Incognito toggle, History button launching chronological History screen, Continue Reading carousel, Latest Released, Last Added, Popular; Shelf with custom and biometric-locked hidden categories, tags, multi-select toolbar, grid/list/compact modes, smart updates, and Update Errors screen; Browse with Sources, Legal Account Sources, Local Vault, opt-in AnymeXExtensionRuntimeBridge Extensions grouped by Mangayomi/Aniyomi-Mihon/Kotatsu, Repo Stores for index.json and index.min.json, and Source Migration; Settings with General, Appearance, Shelf, Reader, Browse, Downloads, Privacy & Security, Data & Sync Policy Matrix, Social master toggle, and About). Wrap RyanYuuki/AnymeXExtensionRuntimeBridge behind ContentSource strictly opt-in (zero pre-installed repos, setupRuntime() only when enabled by user), add META-INF/versions/9/OSGI-INF/MANIFEST.MF exclusion in android/app/build.gradle.kts, forward per-page HTTP headers into Flutter's image loader, build AuthenticatedWebSource with encrypted on-device cookies plus SAF Local Vault with ComicInfo.xml and .nomedia, build the Dual-Engine Reader (Webtoon gapless tiled strip with auto-crop, Continuous Vertical, LTR, RTL, Landscape Double-Page Spread, smart auto-detection, smart page-edge background sampling, GPU night/e-ink filters, tap zones, volume keys, haptic seekbar, Incognito isolation) and Download Queue with Download Ahead, and verify everything passes flutter analyze, flutter test (Drift DAO + ContentSource mock tests), and flutter build apk --debug before reporting completion.
```
