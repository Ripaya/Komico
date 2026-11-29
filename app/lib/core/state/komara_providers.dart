import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../backup/komara_backup_service.dart';
import '../database/komara_db.dart';
import '../database/models.dart';
import '../extensions/bridge_adapter.dart';
import '../extensions/content_source.dart';
import '../legal_sources/authenticated_web_source.dart';
import '../legal_sources/secure_cookie_vault.dart';
import '../local_vault/saf_local_source.dart';
import '../network/dio_client.dart';
import '../network/doh_resolver.dart';
import '../network/rate_limit_interceptor.dart';
import '../platform/komara_platform.dart';
import '../social_crypto/ed25519_signer.dart';
import '../social_crypto/gist_vault_service.dart';
import '../theme/color_tokens.dart';
import '../trackers/anilist_client.dart';
import '../trackers/secondary_trackers.dart';

/// App-wide user preferences persisted in Drift `kv_settings`.
@immutable
class KomaraSettingsState {
  final bool onboardingCompleted;
  final String startTab; // home, shelf, browse
  final bool dynamicColor;
  final KomaraThemeMode themeMode;
  final bool coverDerivedAccent;
  final MotionSpeed motionSpeed;
  final String customAppIcon;
  final bool incognitoMode;
  final bool biometricLockApp;
  final bool flagSecure;
  final DohProvider dohProvider;
  final bool showHiddenCategoriesUnlocked;

  // Reader settings
  final ReaderMode defaultReaderMode;
  final bool smartReaderAutoDetect;
  final double webtoonSidePadding;
  final bool webtoonAutoCrop;
  final TapZonePreset tapZonePreset;
  final bool volumeKeyTurns;
  final bool keepScreenOn;
  final int preloadPageCount;
  final double autoMarkReadThreshold;
  final ReaderColorFilterState colorFilter;

  // Shelf & Downloads settings
  final ShelfViewMode shelfViewMode;
  final int shelfGridColumns;
  final bool wifiOnlyDownloads;
  final int concurrentPages;
  final int concurrentSources;
  final bool autoDownloadNewChapters;
  final int downloadAheadCount;
  final bool autoDeleteReadDownloads;
  final bool downloadAsCbz;
  final String backgroundUpdateFreq;
  final bool skipCompletedUpdates;
  final bool skipUnreadCappedUpdates;

  // Browse & Extensions (strictly opt-in: false by default!)
  final bool extensionsOptedIn;
  final bool showNsfwExtensions;
  final bool showClipsTab;

  // Social settings
  final bool hideAllSocialUi;
  final bool showFollowingStripOnHome;
  final bool defaultBlurSpoilers;
  final String? sovereignHandle;
  final String? gistId;
  final List<String> mutedHandles;

  // Auto-backup settings
  final String autoBackupFrequency;
  final int autoBackupMaxRetained;

  const KomaraSettingsState({
    this.onboardingCompleted = false,
    this.startTab = '/home',
    this.dynamicColor = true,
    this.themeMode = KomaraThemeMode.obsidianDark,
    this.coverDerivedAccent = true,
    this.motionSpeed = MotionSpeed.normal,
    this.customAppIcon = 'editorial_k',
    this.incognitoMode = false,
    this.biometricLockApp = false,
    this.flagSecure = false,
    this.dohProvider = DohProvider.disabled,
    this.showHiddenCategoriesUnlocked = false,
    this.defaultReaderMode = ReaderMode.webtoon,
    this.smartReaderAutoDetect = true,
    this.webtoonSidePadding = 0.0,
    this.webtoonAutoCrop = true,
    this.tapZonePreset = TapZonePreset.lShaped,
    this.volumeKeyTurns = true,
    this.keepScreenOn = true,
    this.preloadPageCount = 4,
    this.autoMarkReadThreshold = 0.85,
    this.colorFilter = const ReaderColorFilterState(),
    this.shelfViewMode = ShelfViewMode.grid,
    this.shelfGridColumns = 3,
    this.wifiOnlyDownloads = true,
    this.concurrentPages = 5,
    this.concurrentSources = 2,
    this.autoDownloadNewChapters = false,
    this.downloadAheadCount = 2,
    this.autoDeleteReadDownloads = false,
    this.downloadAsCbz = true,
    this.backgroundUpdateFreq = 'Every 12 hours',
    this.skipCompletedUpdates = true,
    this.skipUnreadCappedUpdates = true,
    this.extensionsOptedIn = false,
    this.showNsfwExtensions = false,
    this.showClipsTab = true,
    this.hideAllSocialUi = false,
    this.showFollowingStripOnHome = true,
    this.defaultBlurSpoilers = true,
    this.sovereignHandle,
    this.gistId,
    this.mutedHandles = const [],
    this.autoBackupFrequency = 'Weekly',
    this.autoBackupMaxRetained = 5,
  });

  KomaraSettingsState copyWith({
    bool? onboardingCompleted,
    String? startTab,
    bool? dynamicColor,
    KomaraThemeMode? themeMode,
    bool? coverDerivedAccent,
    MotionSpeed? motionSpeed,
    String? customAppIcon,
    bool? incognitoMode,
    bool? biometricLockApp,
    bool? flagSecure,
    DohProvider? dohProvider,
    bool? showHiddenCategoriesUnlocked,
    ReaderMode? defaultReaderMode,
    bool? smartReaderAutoDetect,
    double? webtoonSidePadding,
    bool? webtoonAutoCrop,
    TapZonePreset? tapZonePreset,
    bool? volumeKeyTurns,
    bool? keepScreenOn,
    int? preloadPageCount,
    double? autoMarkReadThreshold,
    ReaderColorFilterState? colorFilter,
    ShelfViewMode? shelfViewMode,
    int? shelfGridColumns,
    bool? wifiOnlyDownloads,
    int? concurrentPages,
    int? concurrentSources,
    bool? autoDownloadNewChapters,
    int? downloadAheadCount,
    bool? autoDeleteReadDownloads,
    bool? downloadAsCbz,
    String? backgroundUpdateFreq,
    bool? skipCompletedUpdates,
    bool? skipUnreadCappedUpdates,
    bool? extensionsOptedIn,
    bool? showNsfwExtensions,
    bool? showClipsTab,
    bool? hideAllSocialUi,
    bool? showFollowingStripOnHome,
    bool? defaultBlurSpoilers,
    String? sovereignHandle,
    String? gistId,
    List<String>? mutedHandles,
    String? autoBackupFrequency,
    int? autoBackupMaxRetained,
  }) {
    return KomaraSettingsState(
      onboardingCompleted: onboardingCompleted ?? this.onboardingCompleted,
      startTab: startTab ?? this.startTab,
      dynamicColor: dynamicColor ?? this.dynamicColor,
      themeMode: themeMode ?? this.themeMode,
      coverDerivedAccent: coverDerivedAccent ?? this.coverDerivedAccent,
      motionSpeed: motionSpeed ?? this.motionSpeed,
      customAppIcon: customAppIcon ?? this.customAppIcon,
      incognitoMode: incognitoMode ?? this.incognitoMode,
      biometricLockApp: biometricLockApp ?? this.biometricLockApp,
      flagSecure: flagSecure ?? this.flagSecure,
      dohProvider: dohProvider ?? this.dohProvider,
      showHiddenCategoriesUnlocked: showHiddenCategoriesUnlocked ?? this.showHiddenCategoriesUnlocked,
      defaultReaderMode: defaultReaderMode ?? this.defaultReaderMode,
      smartReaderAutoDetect: smartReaderAutoDetect ?? this.smartReaderAutoDetect,
      webtoonSidePadding: webtoonSidePadding ?? this.webtoonSidePadding,
      webtoonAutoCrop: webtoonAutoCrop ?? this.webtoonAutoCrop,
      tapZonePreset: tapZonePreset ?? this.tapZonePreset,
      volumeKeyTurns: volumeKeyTurns ?? this.volumeKeyTurns,
      keepScreenOn: keepScreenOn ?? this.keepScreenOn,
      preloadPageCount: preloadPageCount ?? this.preloadPageCount,
      autoMarkReadThreshold: autoMarkReadThreshold ?? this.autoMarkReadThreshold,
      colorFilter: colorFilter ?? this.colorFilter,
      shelfViewMode: shelfViewMode ?? this.shelfViewMode,
      shelfGridColumns: shelfGridColumns ?? this.shelfGridColumns,
      wifiOnlyDownloads: wifiOnlyDownloads ?? this.wifiOnlyDownloads,
      concurrentPages: concurrentPages ?? this.concurrentPages,
      concurrentSources: concurrentSources ?? this.concurrentSources,
      autoDownloadNewChapters: autoDownloadNewChapters ?? this.autoDownloadNewChapters,
      downloadAheadCount: downloadAheadCount ?? this.downloadAheadCount,
      autoDeleteReadDownloads: autoDeleteReadDownloads ?? this.autoDeleteReadDownloads,
      downloadAsCbz: downloadAsCbz ?? this.downloadAsCbz,
      backgroundUpdateFreq: backgroundUpdateFreq ?? this.backgroundUpdateFreq,
      skipCompletedUpdates: skipCompletedUpdates ?? this.skipCompletedUpdates,
      skipUnreadCappedUpdates: skipUnreadCappedUpdates ?? this.skipUnreadCappedUpdates,
      extensionsOptedIn: extensionsOptedIn ?? this.extensionsOptedIn,
      showNsfwExtensions: showNsfwExtensions ?? this.showNsfwExtensions,
      showClipsTab: showClipsTab ?? this.showClipsTab,
      hideAllSocialUi: hideAllSocialUi ?? this.hideAllSocialUi,
      showFollowingStripOnHome: showFollowingStripOnHome ?? this.showFollowingStripOnHome,
      defaultBlurSpoilers: defaultBlurSpoilers ?? this.defaultBlurSpoilers,
      sovereignHandle: sovereignHandle ?? this.sovereignHandle,
      gistId: gistId ?? this.gistId,
      mutedHandles: mutedHandles ?? this.mutedHandles,
      autoBackupFrequency: autoBackupFrequency ?? this.autoBackupFrequency,
      autoBackupMaxRetained: autoBackupMaxRetained ?? this.autoBackupMaxRetained,
    );
  }
}

class KomaraSettingsNotifier extends StateNotifier<KomaraSettingsState> {
  final KomaraDatabase db;
  final KomaraPlatformBridge platform;

  KomaraSettingsNotifier(this.db, this.platform) : super(const KomaraSettingsState()) {
    _hydrate();
  }

  Future<void> _hydrate() async {
    final map = await db.getAllSettings();
    if (map.isEmpty) return;
    state = state.copyWith(
      onboardingCompleted: map['onboarding_completed'] == 'true',
      startTab: map['start_tab'] ?? '/home',
      dynamicColor: map['dynamic_color'] != 'false',
      themeMode: KomaraThemeMode.values.firstWhere(
        (m) => m.name == map['theme_mode'],
        orElse: () => KomaraThemeMode.obsidianDark,
      ),
      coverDerivedAccent: map['cover_derived_accent'] != 'false',
      motionSpeed: MotionSpeed.values.firstWhere(
        (m) => m.name == map['motion_speed'],
        orElse: () => MotionSpeed.normal,
      ),
      incognitoMode: map['incognito_mode'] == 'true',
      biometricLockApp: map['biometric_lock_app'] == 'true',
      flagSecure: map['flag_secure'] == 'true',
      dohProvider: DohProvider.fromName(map['doh_provider']),
      hideAllSocialUi: map['hide_all_social_ui'] == 'true',
      showClipsTab: map['show_clips_tab'] != 'false',
      extensionsOptedIn: map['extensions_opted_in'] == 'true' && kAllowExtensionRuntime,
      sovereignHandle: map['sovereign_handle'],
      gistId: map['gist_id'],
      concurrentPages: int.tryParse(map['concurrent_pages'] ?? '') ?? 5,
      downloadAheadCount: int.tryParse(map['download_ahead_count'] ?? '') ?? 2,
    );
    if (state.flagSecure) {
      await platform.setFlagSecure(true);
    }
  }

  Future<void> update(KomaraSettingsState Function(KomaraSettingsState) fn) async {
    state = fn(state);
    await db.setSetting('onboarding_completed', '${state.onboardingCompleted}');
    await db.setSetting('start_tab', state.startTab);
    await db.setSetting('dynamic_color', '${state.dynamicColor}');
    await db.setSetting('theme_mode', state.themeMode.name);
    await db.setSetting('cover_derived_accent', '${state.coverDerivedAccent}');
    await db.setSetting('motion_speed', state.motionSpeed.name);
    await db.setSetting('incognito_mode', '${state.incognitoMode}');
    await db.setSetting('biometric_lock_app', '${state.biometricLockApp}');
    await db.setSetting('flag_secure', '${state.flagSecure}');
    await db.setSetting('doh_provider', state.dohProvider.name);
    await db.setSetting('hide_all_social_ui', '${state.hideAllSocialUi}');
    await db.setSetting('show_clips_tab', '${state.showClipsTab}');
    await db.setSetting('extensions_opted_in', '${state.extensionsOptedIn}');
    await db.setSetting('concurrent_pages', '${state.concurrentPages}');
    await db.setSetting('download_ahead_count', '${state.downloadAheadCount}');
    if (state.sovereignHandle != null) {
      await db.setSetting('sovereign_handle', state.sovereignHandle!);
    }
    if (state.gistId != null) {
      await db.setSetting('gist_id', state.gistId!);
    }
  }

  Future<void> toggleIncognito() async {
    await update((s) => s.copyWith(incognitoMode: !s.incognitoMode));
  }

  Future<void> setFlagSecure(bool enabled) async {
    await platform.setFlagSecure(enabled);
    await update((s) => s.copyWith(flagSecure: enabled));
  }
}

// -------------------- Core Singleton Providers --------------------

final databaseProvider = Provider<KomaraDatabase>((ref) {
  throw UnimplementedError('databaseProvider must be overridden in ProviderScope');
});

final platformBridgeProvider = Provider<KomaraPlatformBridge>((ref) => KomaraPlatformBridge());

final rateLimitStatusProvider = StateProvider<RateLimitSnapshot>(
  (ref) => const RateLimitSnapshot(remaining: 90, limit: 90),
);

final httpClientProvider = Provider<KomaraHttpClient>((ref) {
  return KomaraHttpClient(
    onRateLimit: (snap) => ref.read(rateLimitStatusProvider.notifier).state = snap,
  );
});

final settingsProvider = StateNotifierProvider<KomaraSettingsNotifier, KomaraSettingsState>((ref) {
  return KomaraSettingsNotifier(ref.watch(databaseProvider), ref.watch(platformBridgeProvider));
});

final secureCookieVaultProvider = Provider<SecureCookieVault>((ref) => SecureCookieVault());

final localVaultSourceProvider = Provider<SafLocalSource>((ref) => SafLocalSource());

final extensionBridgeProvider = Provider<KomaraExtensionBridgeController>(
  (ref) => KomaraExtensionBridgeController(),
);

final legalSourcesProvider = Provider<List<AuthenticatedWebSource>>((ref) {
  final vault = ref.watch(secureCookieVaultProvider);
  return LegalProviders.launchAdapters
      .map((spec) => AuthenticatedWebSource(spec: spec, cookieVault: vault))
      .toList();
});

final anilistClientProvider = Provider<AniListClient>(
  (ref) => AniListClient(
    dio: ref.watch(httpClientProvider).dio,
    db: ref.watch(databaseProvider),
  ),
);

final malClientProvider = Provider<MalPkceClient>(
  (ref) => MalPkceClient(dio: ref.watch(httpClientProvider).dio),
);

final secondaryTrackersProvider = Provider<MangaDexAndKitsuClient>(
  (ref) => MangaDexAndKitsuClient(dio: ref.watch(httpClientProvider).dio),
);

final comicVineClientProvider = Provider<ComicVineClient>(
  (ref) => ComicVineClient(dio: ref.watch(httpClientProvider).dio),
);

final ed25519SignerProvider = Provider<Ed25519Signer>((ref) => Ed25519Signer());

final gistVaultServiceProvider = Provider<GistVaultService>((ref) {
  final svc = GistVaultService(
    dio: ref.watch(httpClientProvider).dio,
    signer: ref.watch(ed25519SignerProvider),
  );
  ref.onDispose(svc.dispose);
  return svc;
});

final backupServiceProvider = Provider<KomaraBackupService>(
  (ref) => KomaraBackupService(ref.watch(databaseProvider)),
);

// -------------------- Reactive Library & Social Data Providers --------------------

final libraryRefreshTickProvider = StateProvider<int>((ref) => 0);

final allWorksProvider = FutureProvider<List<WorkRecord>>((ref) async {
  ref.watch(libraryRefreshTickProvider);
  return ref.watch(databaseProvider).getAllWorks();
});

final shelfWorksProvider = FutureProvider<List<WorkRecord>>((ref) async {
  ref.watch(libraryRefreshTickProvider);
  return ref.watch(databaseProvider).getAllWorks(shelfOnly: true);
});

final categoriesProvider = FutureProvider<List<CategoryRecord>>((ref) async {
  ref.watch(libraryRefreshTickProvider);
  final includeHidden = ref.watch(settingsProvider.select((s) => s.showHiddenCategoriesUnlocked));
  return ref.watch(databaseProvider).getCategories(includeHidden: includeHidden);
});

final historyProvider = FutureProvider.family<List<ReadingHistoryEntry>, String>((ref, query) async {
  ref.watch(libraryRefreshTickProvider);
  return ref.watch(databaseProvider).getHistory(query: query);
});

final workDetailProvider = FutureProvider.family<WorkRecord?, String>((ref, workKey) async {
  ref.watch(libraryRefreshTickProvider);
  return ref.watch(databaseProvider).getWork(workKey);
});

final workUnitsProvider = FutureProvider.family<List<UnitRecord>, String>((ref, workKey) async {
  ref.watch(libraryRefreshTickProvider);
  return ref.watch(databaseProvider).getUnitsForWork(workKey);
});

final downloadTasksProvider = FutureProvider<List<DownloadTaskRecord>>((ref) async {
  ref.watch(libraryRefreshTickProvider);
  return ref.watch(databaseProvider).getDownloadTasks();
});

final syncPoliciesProvider = FutureProvider<List<SyncPolicyRecord>>((ref) async {
  ref.watch(libraryRefreshTickProvider);
  return ref.watch(databaseProvider).getSyncPolicies();
});

final repoStoresProvider = FutureProvider<List<RepoStoreRecord>>((ref) async {
  ref.watch(libraryRefreshTickProvider);
  return ref.watch(databaseProvider).getRepoStores();
});

final updateErrorsProvider = StateProvider<List<UpdateErrorRecord>>((ref) => const []);

/// In-memory social comments & stacks store synchronized with Python Edge Worker.
final socialCommentsProvider = StateProvider<Map<String, List<SocialComment>>>((ref) => const {});
final socialStacksProvider = StateProvider<List<SocialStack>>((ref) => const []);
final socialClipsProvider = StateProvider<List<SocialClip>>((ref) => const []);
final buddyClubsProvider = StateProvider<List<BuddyClub>>((ref) => const []);

/// Resolves all active content sources (Local Vault + Legal Web + Opt-In Bridged Extensions).
final activeContentSourcesProvider = Provider<List<ContentSource>>((ref) {
  final settings = ref.watch(settingsProvider);
  final local = ref.watch(localVaultSourceProvider);
  final legal = ref.watch(legalSourcesProvider);
  final bridge = ref.watch(extensionBridgeProvider);
  return [
    local,
    ...legal,
    if (settings.extensionsOptedIn && bridge.isEnabled) ...bridge.getInstalledMangaSources(),
  ];
});
