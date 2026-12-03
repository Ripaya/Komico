import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../manager/deduplicator.dart';
import '../manager/manager_providers.dart';
import '../manager/models.dart';
import 'anilist_fallback.dart';
import 'clips_fetcher.dart';
import 'extension_source.dart';
import 'mangayomi_runners.dart';
import 'mihon_source.dart';

class RepoExtensionEntry {
  const RepoExtensionEntry({
    required this.repoId,
    required this.repoType,
    required this.name,
    required this.pkgName,
    required this.lang,
    required this.version,
    required this.versionCode,
    required this.downloadUrl,
    this.iconUrl,
    this.baseUrl = '',
    this.engineType = 'mihon',
  });

  final String repoId;
  final String repoType; // 'mihon' | 'mangayomi'
  final String name;
  final String pkgName;
  final String lang;
  final String version;
  final int versionCode;
  final String downloadUrl;
  final String? iconUrl;
  final String baseUrl;
  final String engineType;
}

final mihonBridgeProvider = Provider<MihonBridgeClient>((ref) => MihonBridgeClient());

final anilistFallbackProvider = Provider<AniListMetadataFallback>(
  (ref) => AniListMetadataFallback(buildConfig: ref.watch(buildConfigProvider)),
);

final clipsFetcherProvider = Provider<ClipsFetcher>(
  (ref) => ClipsFetcher(buildConfig: ref.watch(buildConfigProvider)),
);

/// Coordinates all 3 Extension Priority Tiers, repository index parsing, local page caching
/// for the network-isolated Reader, and silent background 3-chapter preloading.
class KomicoFetcherEngine {
  KomicoFetcherEngine({
    required this.mihonBridge,
    required this.anilist,
    required this.deduplicator,
    required this.onLog,
  }) : _cookieJar = CookieJar() {
    _dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 30),
      ),
    )..interceptors.add(CookieManager(_cookieJar));
  }

  final MihonBridgeClient mihonBridge;
  final AniListMetadataFallback anilist;
  final SeriesDeduplicator deduplicator;
  final void Function(String message) onLog;

  final CookieJar _cookieJar;
  late final Dio _dio;
  final LocalArchiveSource _localSource = LocalArchiveSource();

  /// Builds the unified ordered list of active ExtensionSources across all 3 tiers:
  /// Tier 1: Mihon APKs -> Tier 2: Mangayomi Dart/JS -> Tier 3: Local Archives.
  Future<List<ExtensionSource>> loadActiveSources(List<InstalledScriptExtension> installedScripts) async {
    final sources = <ExtensionSource>[];

    // Tier 1: Mihon APKs
    final mihonDescriptors = await mihonBridge.listInstalledExtensions();
    for (final desc in mihonDescriptors) {
      sources.add(MihonExtensionSource(descriptor: desc, bridge: mihonBridge));
    }

    // Tier 2: Mangayomi Dart / JS Scripts
    for (final script in installedScripts.where((s) => s.enabled)) {
      if (script.engineType == 'mangayomiDart') {
        sources.add(MangayomiDartSource(script: script));
      } else {
        sources.add(MangayomiJsSource(script: script));
      }
    }

    // Tier 3: Local Archives (.cbz, .cbr, .epub)
    sources.add(_localSource);
    return sources;
  }

  /// Queries all active sources concurrently, applies AniList metadata fallback when needed,
  /// and runs the 3-step Deduplicator to merge duplicates into CanonicalSeriesGroups.
  Future<List<CanonicalSeriesGroup>> globalSearch({
    required String query,
    required List<ExtensionSource> sources,
  }) async {
    if (query.trim().isEmpty) return const [];
    onLog('Global search "$query" across ${sources.length} sources');

    final candidates = <SeriesCandidate>[];
    final futures = sources.map((source) async {
      try {
        final rawItems = await source.search(query, 1, const {});
        for (final item in rawItems.take(12)) {
          final enriched = await anilist.enrichSeriesItemIfNeeded(item);
          candidates.add(
            SeriesCandidate(
              sourceId: enriched.sourceId,
              sourceName: enriched.sourceName,
              seriesUrl: enriched.seriesUrl,
              title: enriched.title,
              coverUrl: enriched.coverUrl,
              description: enriched.description,
              format: enriched.format,
              genres: enriched.genres,
              synonyms: enriched.synonyms,
            ),
          );
        }
      } catch (e) {
        onLog('Search skipped for ${source.name}: $e');
      }
    });

    await Future.wait(futures);
    return deduplicator.deduplicate(candidates);
  }

  /// Aggregates Popular series across enabled sources, enriched & deduplicated.
  Future<List<CanonicalSeriesGroup>> fetchAggregatedPopular({
    required List<ExtensionSource> sources,
    required Map<ContentFormat, FormatPreference> formatPrefs,
  }) async {
    final candidates = <SeriesCandidate>[];
    final futures = sources.take(6).map((source) async {
      try {
        final items = await source.getPopular(1);
        for (final item in items.take(10)) {
          final enriched = await anilist.enrichSeriesItemIfNeeded(item);
          final pref = formatPrefs[enriched.format] ?? FormatPreference.neutral;
          if (pref == FormatPreference.dislike) continue;
          candidates.add(
            SeriesCandidate(
              sourceId: enriched.sourceId,
              sourceName: enriched.sourceName,
              seriesUrl: enriched.seriesUrl,
              title: enriched.title,
              coverUrl: enriched.coverUrl,
              description: enriched.description,
              format: enriched.format,
              genres: enriched.genres,
              synonyms: enriched.synonyms,
            ),
          );
        }
      } catch (e) {
        onLog('Popular fetch skipped for ${source.name}: $e');
      }
    });

    await Future.wait(futures);
    final grouped = deduplicator.deduplicate(candidates);
    grouped.sort((a, b) {
      final aRank = formatPrefs[a.format] == FormatPreference.like ? 0 : 1;
      final bRank = formatPrefs[b.format] == FormatPreference.like ? 0 : 1;
      return aRank.compareTo(bRank);
    });
    return grouped;
  }

  /// Fetches and caches all page images of a chapter onto local disk so the Reader module
  /// NEVER performs network requests directly (Section 0 Rule 5).
  Future<List<PageImage>> resolveAndCacheChapterPages({
    required ExtensionSource source,
    required String chapterUrl,
    String? downloadedDirPath,
  }) async {
    // 1. Check offline downloaded directory first.
    if (downloadedDirPath != null && downloadedDirPath.isNotEmpty) {
      final dir = Directory(downloadedDirPath);
      if (await dir.exists()) {
        final files = await dir.list().where((e) => e is File).cast<File>().toList()
          ..sort((a, b) => a.path.compareTo(b.path));
        if (files.isNotEmpty) {
          return List.generate(
            files.length,
            (i) => PageImage(index: i, localFilePath: files[i].path),
          );
        }
      }
    }

    // 2. Fetch page descriptors from the extension.
    final pages = await source.getPages(chapterUrl);
    if (pages.isEmpty) return const [];

    final tempDir = await getTemporaryDirectory();
    final chapterHash = sha1.convert(utf8.encode(chapterUrl)).toString().substring(0, 16);
    final cacheDir = Directory(p.join(tempDir.path, 'komico_pages', 'ch_$chapterHash'));
    if (!await cacheDir.exists()) {
      await cacheDir.create(recursive: true);
    }

    final cachedPages = <PageImage>[];
    for (final page in pages) {
      if (page.localFilePath != null && File(page.localFilePath!).existsSync()) {
        cachedPages.add(page);
        continue;
      }
      final url = page.imageUrl;
      if (url == null || url.isEmpty) continue;

      final localPath = p.join(cacheDir.path, '${page.index.toString().padLeft(4, '0')}.img');
      final targetFile = File(localPath);
      if (!await targetFile.exists()) {
        try {
          await _dio.download(
            url,
            localPath,
            options: Options(headers: page.headers),
          );
        } catch (e) {
          onLog('Page cache failed for index ${page.index}: $e');
          continue;
        }
      }
      cachedPages.add(page.withLocalFile(localPath));
    }

    return cachedPages;
  }

  /// Silently preloads up to `preloadCount` (default 3) upcoming chapters into local disk cache.
  Future<void> preloadUpcomingChapters({
    required ExtensionSource source,
    required List<ChapterItem> allChapters,
    required int currentChapterIndex,
    int preloadCount = 3,
  }) async {
    if (allChapters.length < 2) return;
    final isDescending = allChapters.first.chapterNumber > allChapters.last.chapterNumber;
    final step = isDescending ? -1 : 1;

    for (var offset = 1; offset <= preloadCount; offset++) {
      final nextIndex = currentChapterIndex + (offset * step);
      if (nextIndex < 0 || nextIndex >= allChapters.length) break;
      try {
        await resolveAndCacheChapterPages(
          source: source,
          chapterUrl: allChapters[nextIndex].chapterUrl,
        );
      } catch (_) {
        // Silent background preload never interrupts active reading.
      }
    }
  }

  /// Parses Mihon `index.min.json` or Mangayomi repository index JSON.
  Future<List<RepoExtensionEntry>> fetchRepositoryExtensions(RepositoryConfig repo) async {
    final response = await _dio.get<dynamic>(repo.indexUrl);
    final raw = response.data is String ? jsonDecode(response.data as String) : response.data;
    final list = raw is List ? raw : const [];

    final baseUri = Uri.parse(repo.indexUrl);
    final entries = <RepoExtensionEntry>[];

    for (final item in list.whereType<Map<String, dynamic>>()) {
      final isMangayomi = repo.repoType == 'mangayomi' || item.containsKey('sourceCodeUrl');
      if (isMangayomi) {
        final downloadUrl = (item['sourceCodeUrl'] ?? '').toString().trim();
        final pkgName = (item['id'] ?? item['name'] ?? '').toString().trim();
        if (downloadUrl.isEmpty || pkgName.isEmpty) continue;

        final lang = (item['lang'] ?? 'all').toString();
        final isJs = (item['sourceCodeLanguage'] ?? 0) == 1 ||
            downloadUrl.toLowerCase().endsWith('.js');
        final runtime = isJs ? 'mangayomiJs' : 'mangayomiDart';
        entries.add(
          RepoExtensionEntry(
            repoId: repo.id,
            repoType: 'mangayomi',
            name: (item['name'] ?? 'Script').toString(),
            pkgName: pkgName,
            lang: lang,
            version: (item['version'] ?? '1.0.0').toString(),
            versionCode: 1,
            downloadUrl: downloadUrl,
            iconUrl: item['iconUrl'] as String?,
            baseUrl: (item['baseUrl'] ?? '').toString(),
            engineType: runtime,
          ),
        );
      } else {
        final apk = (item['apk'] ?? '').toString().trim();
        final pkg = (item['pkg'] ?? '').toString().trim();
        if (apk.isEmpty || pkg.isEmpty) continue;

        final apkUrl = apk.startsWith('http://') || apk.startsWith('https://')
            ? apk
            : baseUri.resolve('apk/$apk').toString();
        final iconUrl = baseUri.resolve('icon/$pkg.png').toString();
        entries.add(
          RepoExtensionEntry(
            repoId: repo.id,
            repoType: 'mihon',
            name: (item['name'] ?? pkg).toString().replaceFirst('Tachiyomi: ', ''),
            pkgName: pkg,
            lang: (item['lang'] ?? 'all').toString(),
            version: (item['version'] ?? '1.0.0').toString(),
            versionCode: (item['code'] as num?)?.toInt() ?? 1,
            downloadUrl: apkUrl,
            iconUrl: iconUrl,
            engineType: 'mihon',
          ),
        );
      }
    }

    return entries;
  }

  /// Downloads a Mihon APK to cache and invokes Android PackageInstaller via MihonBridgePlugin.
  Future<void> installMihonExtension(RepoExtensionEntry entry) async {
    final cacheDir = await getTemporaryDirectory();
    final safeName = entry.pkgName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final apkPath = p.join(cacheDir.path, '${safeName}_${entry.versionCode}.apk');
    onLog('Downloading Mihon APK: ${entry.name} (${entry.version})');
    await _dio.download(entry.downloadUrl, apkPath);
    await mihonBridge.installExtensionApk(apkPath);
  }

  /// Downloads a Mangayomi Dart or JS script source code ready to register in Drift DB via Manager.
  Future<InstalledScriptExtension> downloadMangayomiScript(RepoExtensionEntry entry) async {
    final response = await _dio.get<String>(
      entry.downloadUrl,
      options: Options(responseType: ResponseType.plain),
    );
    final code = response.data ?? '';
    return InstalledScriptExtension(
      id: entry.pkgName,
      name: entry.name,
      lang: entry.lang,
      engineType: entry.engineType,
      version: entry.version,
      baseUrl: entry.baseUrl,
      sourceCode: code,
      iconUrl: entry.iconUrl,
      enabled: true,
    );
  }
}

final fetcherEngineProvider = Provider<KomicoFetcherEngine>((ref) {
  return KomicoFetcherEngine(
    mihonBridge: ref.watch(mihonBridgeProvider),
    anilist: ref.watch(anilistFallbackProvider),
    deduplicator: ref.watch(deduplicatorProvider),
    onLog: (msg) => ref.read(komicoManagerProvider.notifier).logDiagnostic(msg),
  );
});

final activeSourcesProvider = FutureProvider<List<ExtensionSource>>((ref) async {
  final scripts = ref.watch(komicoManagerProvider.select((s) => s.installedScripts));
  return ref.watch(fetcherEngineProvider).loadActiveSources(scripts);
});
