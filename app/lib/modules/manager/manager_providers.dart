import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import 'cloud_sync_service.dart';
import 'deduplicator.dart';
import 'komico_db.dart';
import 'models.dart';
import 'passkey_service.dart';

/// Shared live opt-in flag read by Sentry's `beforeSend` hook in `main.dart`.
class KomicoTelemetryGate {
  KomicoTelemetryGate._();
  static bool enabled = false;
}

class _PendingDownloadJob {
  const _PendingDownloadJob({
    required this.task,
    required this.resolveImageUrls,
  });

  final DownloadTask task;
  final Future<List<String>> Function() resolveImageUrls;
}

/// Core immutable application state managed solely by the hidden Manager module.
class KomicoAppState {
  const KomicoAppState({
    required this.initialized,
    required this.onboardingCompleted,
    required this.authProvider,
    this.profile,
    required this.preferences,
    required this.library,
    required this.shelves,
    required this.history,
    required this.downloads,
    required this.repositories,
    required this.installedScripts,
    this.lastSyncedAt,
    this.isSyncing = false,
    this.syncError,
    this.diagnosticLogs = const [],
  });

  final bool initialized;
  final bool onboardingCompleted;
  final AuthProviderType authProvider;
  final UserProfile? profile;
  final UserPreferences preferences;
  final List<LibraryEntry> library;
  final List<String> shelves;
  final List<HistoryItem> history;
  final List<DownloadTask> downloads;
  final List<RepositoryConfig> repositories;
  final List<InstalledScriptExtension> installedScripts;
  final DateTime? lastSyncedAt;
  final bool isSyncing;
  final String? syncError;
  final List<String> diagnosticLogs;

  HistoryItem? get continueReading => history.isEmpty ? null : history.first;

  factory KomicoAppState.initial() => KomicoAppState(
        initialized: false,
        onboardingCompleted: false,
        authProvider: AuthProviderType.none,
        preferences: UserPreferences.initial(),
        library: const [],
        shelves: LibraryPayload.defaultShelves,
        history: const [],
        downloads: const [],
        repositories: const [],
        installedScripts: const [],
      );

  KomicoAppState copyWith({
    bool? initialized,
    bool? onboardingCompleted,
    AuthProviderType? authProvider,
    UserProfile? profile,
    bool clearProfile = false,
    UserPreferences? preferences,
    List<LibraryEntry>? library,
    List<String>? shelves,
    List<HistoryItem>? history,
    List<DownloadTask>? downloads,
    List<RepositoryConfig>? repositories,
    List<InstalledScriptExtension>? installedScripts,
    DateTime? lastSyncedAt,
    bool? isSyncing,
    String? syncError,
    bool clearSyncError = false,
    List<String>? diagnosticLogs,
  }) =>
      KomicoAppState(
        initialized: initialized ?? this.initialized,
        onboardingCompleted: onboardingCompleted ?? this.onboardingCompleted,
        authProvider: authProvider ?? this.authProvider,
        profile: clearProfile ? null : (profile ?? this.profile),
        preferences: preferences ?? this.preferences,
        library: library ?? this.library,
        shelves: shelves ?? this.shelves,
        history: history ?? this.history,
        downloads: downloads ?? this.downloads,
        repositories: repositories ?? this.repositories,
        installedScripts: installedScripts ?? this.installedScripts,
        lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
        isSyncing: isSyncing ?? this.isSyncing,
        syncError: clearSyncError ? null : (syncError ?? this.syncError),
        diagnosticLogs: diagnosticLogs ?? this.diagnosticLogs,
      );
}

final buildConfigProvider = Provider<KomicoBuildConfig>((ref) => KomicoBuildConfig.fromEnvironment());

final databaseProvider = Provider<KomicoDatabase>((ref) {
  final db = KomicoDatabase.openDefault();
  ref.onDispose(db.close);
  return db;
});

final deduplicatorProvider = Provider<SeriesDeduplicator>((ref) => SeriesDeduplicator());

final authAndSyncServiceProvider = Provider<KomicoAuthAndSyncService>(
  (ref) => KomicoAuthAndSyncService(buildConfig: ref.watch(buildConfigProvider)),
);

final passkeyRegistryProvider = Provider<PasskeyAndRegistryService>(
  (ref) => PasskeyAndRegistryService(buildConfig: ref.watch(buildConfigProvider)),
);

/// Global UI Scale provider (0.85x to 1.35x, default 1.05x) consumed by MaterialApp & spacing tokens.
final uiScaleProvider = Provider<double>((ref) {
  return ref.watch(komicoManagerProvider.select((s) => s.preferences.uiScale));
});

/// Hidden Manager engine (Section 11): owns Drift persistence, debounced Cloud Sync,
/// persistent download queue, `.komico` backup/restore, and opt-in Sentry crash telemetry.
class KomicoManagerNotifier extends StateNotifier<KomicoAppState> {
  KomicoManagerNotifier({
    required KomicoDatabase db,
    required KomicoAuthAndSyncService authSync,
    required KomicoBuildConfig buildConfig,
  })  : _db = db,
        _authSync = authSync,
        _buildConfig = buildConfig,
        super(KomicoAppState.initial());

  final KomicoDatabase _db;
  final KomicoAuthAndSyncService _authSync;
  final KomicoBuildConfig _buildConfig;

  Timer? _syncDebounce;
  final Queue<_PendingDownloadJob> _downloadQueue = Queue<_PendingDownloadJob>();
  final Set<String> _queuedOrActiveDownloadIds = <String>{};
  int _activeDownloads = 0;

  static const _kvProfile = 'profile_json';
  static const _kvPreferences = 'preferences_json';
  static const _kvShelves = 'shelves_json';
  static const _kvOnboardingDone = 'onboarding_done';

  Future<void> initialize() async {
    try {
      final authProvider = await _authSync.loadSavedProvider();
      final onboardingRaw = await _db.getKv(_kvOnboardingDone);
      final profileRaw = await _db.getKv(_kvProfile);
      final prefsRaw = await _db.getKv(_kvPreferences);
      final shelvesRaw = await _db.getKv(_kvShelves);

      final profile = profileRaw != null ? UserProfile.fromJson(jsonDecode(profileRaw) as Map<String, dynamic>) : null;
      final preferences = prefsRaw != null
          ? UserPreferences.fromJson(jsonDecode(prefsRaw) as Map<String, dynamic>)
          : UserPreferences.initial();
      final shelves = shelvesRaw != null
          ? (jsonDecode(shelvesRaw) as List<dynamic>).map((e) => e.toString()).toList()
          : LibraryPayload.defaultShelves;

      final library = await _db.getLibraryEntries();
      final history = await _db.getHistory();
      final downloads = await _db.getDownloadTasks();
      final repos = await _db.getRepositories();
      final scripts = await _db.getInstalledScripts();

      KomicoTelemetryGate.enabled = preferences.crashDiagnosticsEnabled;
      if (!mounted) return;

      state = state.copyWith(
        initialized: true,
        onboardingCompleted: onboardingRaw == 'true',
        authProvider: authProvider,
        profile: profile,
        preferences: preferences,
        library: library,
        shelves: shelves,
        history: history,
        downloads: downloads,
        repositories: repos,
        installedScripts: scripts,
      );

      logDiagnostic('Manager initialized (${authProvider.name}, ${library.length} library titles)');

      if (authProvider == AuthProviderType.google || authProvider == AuthProviderType.github) {
        unawaited(syncNow());
      }
    } catch (e, st) {
      await captureError(e, st, context: 'manager.initialize');
      if (mounted) {
        state = state.copyWith(initialized: true);
      }
    }
  }

  void logDiagnostic(String message) {
    final timestamp = DateTime.now().toIso8601String().substring(11, 19);
    final updated = ['[$timestamp] $message', ...state.diagnosticLogs];
    state = state.copyWith(
      diagnosticLogs: updated.length > 150 ? updated.sublist(0, 150) : updated,
    );
  }

  Future<void> captureError(Object error, StackTrace stackTrace, {String? context}) async {
    logDiagnostic('ERROR${context != null ? ' ($context)' : ''}: $error');
    if (state.preferences.crashDiagnosticsEnabled && _buildConfig.sentryDsn.isNotEmpty) {
      await Sentry.captureException(error, stackTrace: stackTrace);
    }
  }

  // ---------------------------------------------------------------------------
  // Authentication & Onboarding Persistence
  // ---------------------------------------------------------------------------

  Future<void> completeAuthWithSnapshot({
    required AuthProviderType provider,
    required CloudVaultSnapshot snapshot,
    required bool isExistingLogin,
  }) async {
    final profile = snapshot.profile ?? state.profile;
    final preferences = snapshot.preferences ?? state.preferences;

    if (snapshot.library != null) {
      await _db.setKv(_kvShelves, jsonEncode(snapshot.library!.shelves));
      for (final entry in snapshot.library!.entries) {
        await _db.upsertLibraryEntry(entry);
      }
    }
    if (snapshot.history != null) {
      for (final item in snapshot.history!.items) {
        await _db.upsertHistory(item);
      }
    }
    if (profile != null) {
      await _db.setKv(_kvProfile, jsonEncode(profile.toJson()));
    }
    await _db.setKv(_kvPreferences, jsonEncode(preferences.toJson()));

    final onboardingAlreadyDone = isExistingLogin && snapshot.profile != null;
    if (onboardingAlreadyDone) {
      await _db.setKv(_kvOnboardingDone, 'true');
    }

    KomicoTelemetryGate.enabled = preferences.crashDiagnosticsEnabled;

    final library = await _db.getLibraryEntries();
    final history = await _db.getHistory();
    if (!mounted) return;

    state = state.copyWith(
      authProvider: provider,
      profile: profile,
      preferences: preferences,
      library: library,
      shelves: snapshot.library?.shelves ?? state.shelves,
      history: history,
      onboardingCompleted: onboardingAlreadyDone,
      lastSyncedAt: DateTime.now().toUtc(),
      clearSyncError: true,
    );
  }

  Future<void> saveProfile(UserProfile profile) async {
    await _db.setKv(_kvProfile, jsonEncode(profile.toJson()));
    if (!mounted) return;
    state = state.copyWith(profile: profile);
    _scheduleSync();
  }

  Future<void> updatePreferences(UserPreferences preferences) async {
    KomicoTelemetryGate.enabled = preferences.crashDiagnosticsEnabled;
    await _db.setKv(_kvPreferences, jsonEncode(preferences.toJson()));
    if (!mounted) return;
    state = state.copyWith(preferences: preferences);
    _scheduleSync();
  }

  Future<void> markOnboardingCompleted() async {
    await _db.setKv(_kvOnboardingDone, 'true');
    if (!mounted) return;
    state = state.copyWith(onboardingCompleted: true);
    await syncNow();
  }

  Future<void> signOut() async {
    _syncDebounce?.cancel();
    KomicoTelemetryGate.enabled = false;
    await _authSync.signOut();
    await _db.deleteKv(_kvOnboardingDone);
    await _db.deleteKv(_kvProfile);
    if (!mounted) return;
    state = state.copyWith(
      authProvider: AuthProviderType.none,
      onboardingCompleted: false,
      clearProfile: true,
      clearSyncError: true,
      isSyncing: false,
    );
  }

  // ---------------------------------------------------------------------------
  // Library & History Mutations (All Persistence Flows Through Manager)
  // ---------------------------------------------------------------------------

  Future<void> saveToLibrary(LibraryEntry entry) async {
    await _db.upsertLibraryEntry(entry);
    final updated = await _db.getLibraryEntries();
    state = state.copyWith(library: updated);
    _scheduleSync();
  }

  Future<void> removeFromLibrary(String canonicalId, String sourceId) async {
    await _db.removeLibraryEntry(canonicalId, sourceId);
    final updated = await _db.getLibraryEntries();
    state = state.copyWith(library: updated);
    _scheduleSync();
  }

  Future<void> recordReadingProgress(HistoryItem item) async {
    await _db.upsertHistory(item);
    final updated = await _db.getHistory();
    state = state.copyWith(history: updated);

    if (state.preferences.autoDeleteReadChapters && item.progress >= 0.98) {
      await _cleanupDownloadedChapter(item.canonicalId, item.chapterUrl);
    }
    _scheduleSync();
  }

  // ---------------------------------------------------------------------------
  // Extension Repositories & Installed Mangayomi Scripts
  // ---------------------------------------------------------------------------

  Future<void> addOrUpdateRepository(RepositoryConfig repo) async {
    await _db.upsertRepository(repo);
    final repos = await _db.getRepositories();
    state = state.copyWith(repositories: repos);
    logDiagnostic('Repository saved: ${repo.name} (${repo.repoType})');
  }

  Future<void> removeRepository(String id) async {
    await _db.deleteRepository(id);
    final repos = await _db.getRepositories();
    state = state.copyWith(repositories: repos);
  }

  Future<void> installScriptExtension(InstalledScriptExtension ext) async {
    await _db.upsertInstalledScript(ext);
    final scripts = await _db.getInstalledScripts();
    state = state.copyWith(installedScripts: scripts);
    logDiagnostic('Installed ${ext.engineType} extension: ${ext.name}');
  }

  Future<void> removeScriptExtension(String id) async {
    await _db.deleteInstalledScript(id);
    final scripts = await _db.getInstalledScripts();
    state = state.copyWith(installedScripts: scripts);
  }

  // ---------------------------------------------------------------------------
  // Debounced Zero-Backend Cloud Sync (Last-Write-Wins via updatedAt)
  // ---------------------------------------------------------------------------

  void _scheduleSync() {
    if (state.authProvider != AuthProviderType.google && state.authProvider != AuthProviderType.github) {
      return;
    }
    _syncDebounce?.cancel();
    _syncDebounce = Timer(const Duration(seconds: 3), () => unawaited(syncNow()));
  }

  Future<void> syncNow() async {
    if (state.isSyncing) return;
    if (state.authProvider != AuthProviderType.google && state.authProvider != AuthProviderType.github) {
      return;
    }
    state = state.copyWith(isSyncing: true, clearSyncError: true);

    try {
      final adapter = await _authSync.getActiveAdapter();
      if (adapter == null) {
        state = state.copyWith(isSyncing: false, syncError: 'Cloud session unavailable. Sign in again.');
        return;
      }

      final remote = await adapter.pullVault();
      final localLibrary = LibraryPayload(
        shelves: state.shelves,
        entries: state.library,
        updatedAt: DateTime.now().toUtc(),
      );
      final localHistory = HistoryPayload(
        items: state.history,
        updatedAt: DateTime.now().toUtc(),
      );

      final mergedLibrary = remote.library != null
          ? KomicoAuthAndSyncService.mergeLibraries(localLibrary, remote.library!)
          : localLibrary;
      final mergedHistory = remote.history != null
          ? KomicoAuthAndSyncService.mergeHistory(localHistory, remote.history!)
          : localHistory;
      final mergedPrefs = (remote.preferences != null &&
              remote.preferences!.updatedAt.isAfter(state.preferences.updatedAt))
          ? remote.preferences!
          : state.preferences;
      final mergedProfile = state.profile ?? remote.profile;

      // Persist merged results locally.
      KomicoTelemetryGate.enabled = mergedPrefs.crashDiagnosticsEnabled;
      if (mergedProfile != null) {
        await _db.setKv(_kvProfile, jsonEncode(mergedProfile.toJson()));
      }
      await _db.setKv(_kvPreferences, jsonEncode(mergedPrefs.toJson()));
      await _db.setKv(_kvShelves, jsonEncode(mergedLibrary.shelves));
      for (final entry in mergedLibrary.entries) {
        await _db.upsertLibraryEntry(entry);
      }
      for (final item in mergedHistory.items) {
        await _db.upsertHistory(item);
      }

      final filesToPush = <String, Map<String, dynamic>>{
        if (mergedProfile != null) 'profile.json': mergedProfile.toJson(),
        'preferences.json': mergedPrefs.toJson(),
        'library.json': mergedLibrary.toJson(),
        'history.json': mergedHistory.toJson(),
      };
      await adapter.pushFiles(filesToPush);

      final refreshedLibrary = await _db.getLibraryEntries();
      final refreshedHistory = await _db.getHistory();
      if (!mounted) return;

      state = state.copyWith(
        profile: mergedProfile,
        preferences: mergedPrefs,
        shelves: mergedLibrary.shelves,
        library: refreshedLibrary,
        history: refreshedHistory,
        isSyncing: false,
        lastSyncedAt: DateTime.now().toUtc(),
      );
      logDiagnostic('Cloud sync completed via ${adapter.providerType.name}');
    } catch (e, st) {
      await captureError(e, st, context: 'manager.syncNow');
      if (mounted) {
        state = state.copyWith(isSyncing: false, syncError: e.toString());
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Persistent Offline Download Queue
  // ---------------------------------------------------------------------------

  static String deterministicDownloadId(String canonicalId, String chapterUrl) {
    final hash = sha1.convert(utf8.encode(chapterUrl)).toString().substring(0, 16);
    return '${canonicalId}_$hash';
  }

  Future<void> enqueueChapterDownload({
    required String canonicalId,
    required String sourceId,
    required String seriesTitle,
    required String chapterUrl,
    required String chapterTitle,
    required double chapterNumber,
    required Future<List<String>> Function() resolveImageUrls,
  }) async {
    final taskId = deterministicDownloadId(canonicalId, chapterUrl);
    if (_queuedOrActiveDownloadIds.contains(taskId)) return;

    final task = DownloadTask(
      id: taskId,
      canonicalId: canonicalId,
      sourceId: sourceId,
      seriesTitle: seriesTitle,
      chapterUrl: chapterUrl,
      chapterTitle: chapterTitle,
      chapterNumber: chapterNumber,
      status: DownloadStatus.queued,
      updatedAt: DateTime.now().toUtc(),
    );
    await _db.upsertDownloadTask(task);
    if (!mounted) return;
    state = state.copyWith(downloads: await _db.getDownloadTasks());

    _queuedOrActiveDownloadIds.add(taskId);
    _downloadQueue.add(_PendingDownloadJob(task: task, resolveImageUrls: resolveImageUrls));
    _drainDownloadQueue();
  }

  void _drainDownloadQueue() {
    if (!mounted) return;
    final concurrency = state.preferences.downloadConcurrency.clamp(1, 5);
    while (_activeDownloads < concurrency && _downloadQueue.isNotEmpty) {
      final job = _downloadQueue.removeFirst();
      _activeDownloads++;
      unawaited(_runDownloadJob(job));
    }
  }

  Future<void> _runDownloadJob(_PendingDownloadJob job) async {
    final task = job.task;
    final dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 20)));

    try {
      final baseDir = await getApplicationDocumentsDirectory();
      final chapterDir = Directory(p.join(baseDir.path, 'komico_downloads', task.id));
      await chapterDir.create(recursive: true);

      final urls = await job.resolveImageUrls();
      if (urls.isEmpty) {
        throw StateError('No downloadable page URLs resolved for ${task.chapterTitle}.');
      }
      var completed = 0;

      for (var i = 0; i < urls.length; i++) {
        final targetFile = File(p.join(chapterDir.path, '${i.toString().padLeft(4, '0')}.img'));
        var attempts = 0;
        while (attempts < 3) {
          try {
            await dio.download(urls[i], targetFile.path);
            break;
          } catch (_) {
            attempts++;
            if (attempts >= 3) rethrow;
            await Future<void>.delayed(Duration(milliseconds: 600 * attempts));
          }
        }
        completed++;
        await _db.upsertDownloadTask(
          DownloadTask(
            id: task.id,
            canonicalId: task.canonicalId,
            sourceId: task.sourceId,
            seriesTitle: task.seriesTitle,
            chapterUrl: task.chapterUrl,
            chapterTitle: task.chapterTitle,
            chapterNumber: task.chapterNumber,
            status: DownloadStatus.downloading,
            downloadedPages: completed,
            totalPages: urls.length,
            localDir: chapterDir.path,
            updatedAt: DateTime.now().toUtc(),
          ),
        );
        if (mounted) {
          state = state.copyWith(downloads: await _db.getDownloadTasks());
        }
      }

      await _db.upsertDownloadTask(
        DownloadTask(
          id: task.id,
          canonicalId: task.canonicalId,
          sourceId: task.sourceId,
          seriesTitle: task.seriesTitle,
          chapterUrl: task.chapterUrl,
          chapterTitle: task.chapterTitle,
          chapterNumber: task.chapterNumber,
          status: DownloadStatus.completed,
          downloadedPages: urls.length,
          totalPages: urls.length,
          localDir: chapterDir.path,
          updatedAt: DateTime.now().toUtc(),
        ),
      );
      await _db.setLibraryDownloaded(task.canonicalId, task.sourceId, true);
      await _enforceStorageLimit();
      if (mounted) {
        state = state.copyWith(
          downloads: await _db.getDownloadTasks(),
          library: await _db.getLibraryEntries(),
        );
        logDiagnostic('Downloaded ${task.seriesTitle} — ${task.chapterTitle}');
      }
    } catch (e, st) {
      await captureError(e, st, context: 'manager.download');
      await _db.upsertDownloadTask(
        DownloadTask(
          id: task.id,
          canonicalId: task.canonicalId,
          sourceId: task.sourceId,
          seriesTitle: task.seriesTitle,
          chapterUrl: task.chapterUrl,
          chapterTitle: task.chapterTitle,
          chapterNumber: task.chapterNumber,
          status: DownloadStatus.failed,
          retryCount: task.retryCount + 1,
          errorMessage: e.toString(),
          updatedAt: DateTime.now().toUtc(),
        ),
      );
      if (mounted) {
        state = state.copyWith(downloads: await _db.getDownloadTasks());
      }
    } finally {
      dio.close();
      _queuedOrActiveDownloadIds.remove(task.id);
      _activeDownloads = (_activeDownloads - 1).clamp(0, 100);
      _drainDownloadQueue();
    }
  }

  Future<void> _refreshLibraryDownloadedFlag(String canonicalId, String sourceId) async {
    final remaining = await _db.getDownloadTasks();
    final hasCompleted = remaining.any(
      (t) =>
          t.canonicalId == canonicalId &&
          t.sourceId == sourceId &&
          t.status == DownloadStatus.completed,
    );
    await _db.setLibraryDownloaded(canonicalId, sourceId, hasCompleted);
  }

  Future<void> _cleanupDownloadedChapter(String canonicalId, String chapterUrl) async {
    final matching = state.downloads
        .where((t) => t.canonicalId == canonicalId && t.chapterUrl == chapterUrl)
        .toList();
    for (final task in matching) {
      if (task.localDir != null) {
        final dir = Directory(task.localDir!);
        if (await dir.exists()) await dir.delete(recursive: true);
      }
      await _db.deleteDownloadTask(task.id);
      await _refreshLibraryDownloadedFlag(task.canonicalId, task.sourceId);
    }
    if (mounted) {
      state = state.copyWith(
        downloads: await _db.getDownloadTasks(),
        library: await _db.getLibraryEntries(),
      );
    }
  }

  Future<void> _enforceStorageLimit() async {
    final maxBytes = state.preferences.maxStorageMb * 1024 * 1024;
    final baseDir = await getApplicationDocumentsDirectory();
    final root = Directory(p.join(baseDir.path, 'komico_downloads'));
    if (!await root.exists()) return;

    var totalBytes = 0;
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is File) totalBytes += await entity.length();
    }
    if (totalBytes <= maxBytes) return;

    final allTasks = await _db.getDownloadTasks();
    final completed = allTasks.where((t) => t.status == DownloadStatus.completed).toList()
      ..sort((a, b) => a.updatedAt.compareTo(b.updatedAt));
    for (final oldest in completed) {
      if (totalBytes <= maxBytes) break;
      if (oldest.localDir != null) {
        final dir = Directory(oldest.localDir!);
        if (await dir.exists()) {
          await for (final f in dir.list(recursive: true)) {
            if (f is File) totalBytes -= await f.length();
          }
          await dir.delete(recursive: true);
        }
      }
      await _db.deleteDownloadTask(oldest.id);
      await _refreshLibraryDownloadedFlag(oldest.canonicalId, oldest.sourceId);
    }
  }

  // ---------------------------------------------------------------------------
  // Local .komico Backup & Cache Clearing
  // ---------------------------------------------------------------------------

  Future<File> exportLocalBackup() async {
    final dir = await getApplicationDocumentsDirectory();
    final fileName = 'komico_backup_${DateTime.now().millisecondsSinceEpoch}.komico';
    return _authSync.exportKomicoBackup(
      destination: File(p.join(dir.path, fileName)),
      profile: state.profile,
      preferences: state.preferences,
      library: LibraryPayload(
        shelves: state.shelves,
        entries: state.library,
        updatedAt: DateTime.now().toUtc(),
      ),
      history: HistoryPayload(
        items: state.history,
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  Future<void> importLocalBackup(File file) async {
    final snapshot = await _authSync.importKomicoBackup(file);
    await completeAuthWithSnapshot(
      provider: state.authProvider == AuthProviderType.none ? AuthProviderType.guest : state.authProvider,
      snapshot: snapshot,
      isExistingLogin: true,
    );
    logDiagnostic('Imported .komico backup from ${file.path}');
  }

  Future<int> clearImageCache() async {
    final cacheDir = await getTemporaryDirectory();
    var clearedBytes = 0;
    final readerCache = Directory(p.join(cacheDir.path, 'komico_pages'));
    if (await readerCache.exists()) {
      await for (final entity in readerCache.list(recursive: true)) {
        if (entity is File) clearedBytes += await entity.length();
      }
      await readerCache.delete(recursive: true);
    }
    logDiagnostic('Cleared ${(clearedBytes / (1024 * 1024)).toStringAsFixed(1)} MB page cache');
    return clearedBytes;
  }

  @override
  void dispose() {
    _syncDebounce?.cancel();
    super.dispose();
  }
}

final komicoManagerProvider = StateNotifierProvider<KomicoManagerNotifier, KomicoAppState>((ref) {
  final notifier = KomicoManagerNotifier(
    db: ref.watch(databaseProvider),
    authSync: ref.watch(authAndSyncServiceProvider),
    buildConfig: ref.watch(buildConfigProvider),
  );
  unawaited(notifier.initialize());
  return notifier;
});
