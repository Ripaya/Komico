import 'package:anymex_extension_runtime_bridge/anymex_extension_runtime_bridge.dart' as bridge;
import 'package:get/get.dart';

import 'content_source.dart';

/// Compile-time switch: true on GitHub/Obtainium flavor, false on Play Store Clean flavor.
const bool kAllowExtensionRuntime = bool.fromEnvironment(
  'KOMARA_ALLOW_EXTENSIONS',
  defaultValue: true,
);

/// Strictly opt-in adapter wrapping RyanYuuki/AnymeXExtensionRuntimeBridge behind [ContentSource].
///
/// INVARIANTS (Sections 1 & 5.2):
/// - Pure Dart wrapper around AnymeXExtensionRuntimeBridge.
/// - Zero pre-installed extension repositories.
/// - `AnymeXExtensionBridge.init` and `AnymeXRuntimeBridge.setupRuntime()` are NEVER
///   called until the user explicitly opts in via Browse -> Repos.
class KomaraExtensionBridgeController {
  bool _enabled = false;
  bool _runtimeReady = false;
  String? _lastError;

  bool get isCompiledWithExtensionSupport => kAllowExtensionRuntime;
  bool get isEnabled => _enabled;
  bool get isRuntimeReady => _runtimeReady;
  String? get lastError => _lastError;

  /// Explicitly opt in and initialize the AnymeX Extension Runtime Bridge.
  Future<bool> enableAndInitializeRuntime() async {
    if (!kAllowExtensionRuntime) {
      _lastError = 'Extension runtime is disabled in this Play Store clean build.';
      return false;
    }
    try {
      await bridge.AnymeXExtensionBridge.init(
        projectName: 'Komara',
        getDirectory: bridge.AnymeXExtensionBridge.defaultGetDirectory(
          appFolderName: 'KomaraExtensions',
        ),
      );
      await bridge.AnymeXRuntimeBridge.checkAndInitialize();
      if (!bridge.AnymeXRuntimeBridge.controller.isReady.value) {
        await bridge.AnymeXRuntimeBridge.setupRuntime();
      }
      final manager = Get.find<bridge.ExtensionManager>();
      await manager.onRuntimeBridgeInitialization();
      _enabled = true;
      _runtimeReady = true;
      _lastError = null;
      return true;
    } catch (e) {
      _lastError = e.toString();
      _enabled = true;
      _runtimeReady = false;
      return false;
    }
  }

  /// Registers a user-supplied repository URL (Mangayomi index.json or Mihon index.min.json).
  Future<void> addRepository(String repoUrl, {required String backend}) async {
    if (!_enabled || !kAllowExtensionRuntime) {
      throw StateError('Enable Extension Support in Browse -> Repos first.');
    }
    final manager = Get.find<bridge.ExtensionManager>();
    final managerId = switch (backend) {
      'mihon' || 'aniyomi' => 'aniyomi',
      'kotatsu' => 'kotatsu',
      'sora' => 'sora',
      _ => 'mangayomi',
    };
    await manager.addRepo(repoUrl, bridge.ItemType.manga, managerId);
    await manager.refreshExtensions(refreshAvailableSource: true);
  }

  List<ContentSource> getInstalledMangaSources() {
    if (!_enabled || !kAllowExtensionRuntime || !Get.isRegistered<bridge.ExtensionManager>()) {
      return const [];
    }
    final manager = Get.find<bridge.ExtensionManager>();
    return manager.installedMangaExtensions
        .map((src) => BridgedContentSource(src))
        .toList(growable: false);
  }

  List<bridge.Source> getAvailableMangaExtensions() {
    if (!_enabled || !kAllowExtensionRuntime || !Get.isRegistered<bridge.ExtensionManager>()) {
      return const [];
    }
    final manager = Get.find<bridge.ExtensionManager>();
    return manager.availableMangaExtensions.toList(growable: false);
  }

  Future<void> installExtension(bridge.Source source) async {
    if (!_enabled || !kAllowExtensionRuntime) return;
    await source.install();
    await refreshAll();
  }

  Future<void> refreshAll() async {
    if (!_enabled || !kAllowExtensionRuntime || !Get.isRegistered<bridge.ExtensionManager>()) {
      return;
    }
    final manager = Get.find<bridge.ExtensionManager>();
    await manager.refreshExtensions(refreshAvailableSource: true);
  }

  Future<void> disableRuntime() async {
    _enabled = false;
    _runtimeReady = false;
  }
}

/// Adapts a single [bridge.Source] from AnymeXExtensionRuntimeBridge to Komara's [ContentSource].
/// Forwards every [bridge.PageUrl.headers] map directly into [ReaderPage.headers] so
/// hotlink-protected sources never return HTTP 403.
class BridgedContentSource implements ContentSource {
  final bridge.Source _source;

  BridgedContentSource(this._source);

  @override
  String get id => _source.uniqueId;

  @override
  String get name => _source.name ?? 'Extension Source';

  @override
  String get lang => _source.lang ?? 'en';

  @override
  SourceOrigin get origin => switch (_source.managerId?.toLowerCase()) {
        'aniyomi' => SourceOrigin.bridgeAniyomi,
        'kotatsu' => SourceOrigin.bridgeKotatsu,
        'sora' => SourceOrigin.bridgeSora,
        _ => SourceOrigin.bridgeMangayomi,
      };

  @override
  bool get supportsLatest => _source.supportsLatest ?? false;

  @override
  bool get isNsfw => _source.isNsfw ?? false;

  @override
  Future<WorkPage> getPopular(int page) async {
    final res = await _source.methods.getPopular(page);
    return WorkPage(
      items: res.list
          .map(
            (m) => WorkSummary(
              title: m.title ?? 'Untitled',
              url: m.url ?? '',
              coverUrl: m.cover ?? '',
              author: m.author,
            ),
          )
          .toList(),
      hasNextPage: res.hasNextPage,
    );
  }

  @override
  Future<WorkPage> getLatestUpdates(int page) async {
    final res = await _source.methods.getLatestUpdates(page);
    return WorkPage(
      items: res.list
          .map(
            (m) => WorkSummary(
              title: m.title ?? 'Untitled',
              url: m.url ?? '',
              coverUrl: m.cover ?? '',
              author: m.author,
            ),
          )
          .toList(),
      hasNextPage: res.hasNextPage,
    );
  }

  @override
  Future<WorkPage> search(String query, int page, List<SourceFilter> filters) async {
    final res = await _source.methods.search(
      query,
      page,
      filters.map((f) => f.value).toList(),
    );
    return WorkPage(
      items: res.list
          .map(
            (m) => WorkSummary(
              title: m.title ?? 'Untitled',
              url: m.url ?? '',
              coverUrl: m.cover ?? '',
              author: m.author,
            ),
          )
          .toList(),
      hasNextPage: res.hasNextPage,
    );
  }

  @override
  Future<WorkDetail> getWorkDetail(String workUrl) async {
    final detail = await _source.methods.getDetail(bridge.DMedia(url: workUrl));
    return WorkDetail(
      title: detail.title ?? 'Untitled',
      url: detail.url ?? workUrl,
      coverUrl: detail.cover ?? '',
      synopsis: detail.description ?? '',
      author: detail.author ?? '',
      artist: detail.artist ?? '',
      genres: detail.genre ?? const [],
    );
  }

  @override
  Future<List<UnitItem>> getUnitList(String workUrl) async {
    final detail = await _source.methods.getDetail(bridge.DMedia(url: workUrl));
    final episodes = detail.episodes ?? const <bridge.DEpisode>[];
    return episodes.asMap().entries.map((entry) {
      final ep = entry.value;
      final parsedNum = double.tryParse(ep.episodeNumber) ?? (episodes.length - entry.key).toDouble();
      final uploaded = int.tryParse(ep.dateUpload ?? '') ?? DateTime.now().millisecondsSinceEpoch;
      return UnitItem(
        title: ep.name ?? 'Chapter $parsedNum',
        url: ep.url ?? '',
        unitNum: parsedNum,
        scanlator: ep.scanlator ?? '',
        uploadedAt: uploaded,
      );
    }).toList();
  }

  @override
  Future<List<ReaderPage>> getPageList(String unitUrl) async {
    final pages = await _source.methods.getPageList(
      bridge.DEpisode(url: unitUrl, episodeNumber: '0'),
    );
    return pages.asMap().entries.map((entry) {
      final p = entry.value;
      final forwardedHeaders = <String, String>{
        ...getImageHeaders(p.url),
        if (p.headers != null) ...p.headers!,
      };
      return ReaderPage(
        index: entry.key,
        imageUrl: p.url,
        headers: forwardedHeaders,
      );
    }).toList();
  }

  @override
  Map<String, String> getImageHeaders(String imageUrl) {
    final base = _source.baseUrl ?? '';
    return {
      if (base.isNotEmpty) 'Referer': base,
      'User-Agent': 'Mozilla/5.0 (Android 14; Mobile) AppleWebKit/537.36 Komara/1.0',
    };
  }
}
