import 'dart:convert';
import 'dart:typed_data';

enum SourceOrigin {
  bridgeMangayomi,
  bridgeAniyomi,
  bridgeKotatsu,
  bridgeSora,
  legalWeb,
  localVault;

  String get badgeLabel => switch (this) {
        SourceOrigin.bridgeMangayomi => 'Mangayomi',
        SourceOrigin.bridgeAniyomi => 'Aniyomi / Mihon',
        SourceOrigin.bridgeKotatsu => 'Kotatsu',
        SourceOrigin.bridgeSora => 'Sora',
        SourceOrigin.legalWeb => 'Official',
        SourceOrigin.localVault => 'Local Vault',
      };
}

class SourceFilter {
  final String key;
  final String label;
  final Object? value;

  const SourceFilter({required this.key, required this.label, this.value});
}

class WorkSummary {
  final String title;
  final String url;
  final String coverUrl;
  final String? author;

  const WorkSummary({
    required this.title,
    required this.url,
    this.coverUrl = '',
    this.author,
  });
}

class WorkPage {
  final List<WorkSummary> items;
  final bool hasNextPage;

  const WorkPage({required this.items, this.hasNextPage = false});
}

class WorkDetail {
  final String title;
  final String url;
  final String coverUrl;
  final String synopsis;
  final String author;
  final String artist;
  final String status;
  final List<String> genres;

  const WorkDetail({
    required this.title,
    required this.url,
    this.coverUrl = '',
    this.synopsis = '',
    this.author = '',
    this.artist = '',
    this.status = 'Ongoing',
    this.genres = const [],
  });
}

class UnitItem {
  final String title;
  final String url;
  final double unitNum;
  final String scanlator;
  final int uploadedAt;
  final String unitType;

  const UnitItem({
    required this.title,
    required this.url,
    required this.unitNum,
    this.scanlator = '',
    required this.uploadedAt,
    this.unitType = 'chapter',
  });
}

/// Unified reader page descriptor.
/// Supports remote URLs (with forwarded HTTP Referer/Cookie/User-Agent headers),
/// local filesystem paths, or in-memory extracted archive bytes (CBZ/ZIP).
class ReaderPage {
  final int index;
  final String? imageUrl;
  final String? localFilePath;
  final Uint8List? memoryBytes;
  final Map<String, String> headers;
  final int? width;
  final int? height;

  const ReaderPage({
    required this.index,
    this.imageUrl,
    this.localFilePath,
    this.memoryBytes,
    this.headers = const {},
    this.width,
    this.height,
  });
}

/// Unified Dart ContentSource contract (Section 5.1).
/// Every source — Mangayomi, Aniyomi/Mihon, Kotatsu, Legal Account WebView,
/// or Local CBZ Vault — implements this single clean interface.
abstract class ContentSource {
  String get id;
  String get name;
  String get lang;
  SourceOrigin get origin;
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

/// Parsed extension catalog entry from Mangayomi `index.json` or Mihon/Aniyomi `index.min.json`.
class RepoExtensionEntry {
  final String id;
  final String name;
  final String lang;
  final String version;
  final String iconUrl;
  final String backend; // mangayomi, aniyomi, kotatsu, sora
  final bool isNsfw;
  final String repoUrl;
  final String? pkgUrl;

  const RepoExtensionEntry({
    required this.id,
    required this.name,
    required this.lang,
    required this.version,
    required this.iconUrl,
    required this.backend,
    required this.isNsfw,
    required this.repoUrl,
    this.pkgUrl,
  });
}

/// Parses both Mangayomi `index.json` and Mihon/Aniyomi `index.min.json` repository indexes.
abstract final class RepoIndexParser {
  static String detectFormat(String url, dynamic decodedJson) {
    if (url.endsWith('index.min.json')) return 'mihon';
    if (decodedJson is List && decodedJson.isNotEmpty && decodedJson.first is Map) {
      final first = decodedJson.first as Map;
      if (first.containsKey('apk') || first.containsKey('pkg')) return 'mihon';
      if (first.containsKey('sourceCodeUrl') || first.containsKey('itemType')) {
        return 'mangayomi';
      }
    }
    return 'mangayomi';
  }

  static List<RepoExtensionEntry> parse(String repoUrl, String rawJson) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! List) return const [];
    final format = detectFormat(repoUrl, decoded);
    final entries = <RepoExtensionEntry>[];

    for (final raw in decoded) {
      if (raw is! Map) continue;
      if (format == 'mihon') {
        final pkg = raw['pkg']?.toString() ?? raw['name']?.toString() ?? '';
        final sources = raw['sources'] as List?;
        final lang = raw['lang']?.toString() ?? 'en';
        entries.add(
          RepoExtensionEntry(
            id: pkg,
            name: (raw['name']?.toString() ?? pkg).replaceFirst('Tachiyomi: ', ''),
            lang: lang,
            version: raw['version']?.toString() ?? '1.0.0',
            iconUrl: '',
            backend: 'aniyomi',
            isNsfw: raw['nsfw'] == 1 || raw['nsfw'] == true,
            repoUrl: repoUrl,
            pkgUrl: raw['apk']?.toString(),
          ),
        );
        if (sources != null && sources.isEmpty) {
          continue;
        }
      } else {
        entries.add(
          RepoExtensionEntry(
            id: raw['id']?.toString() ?? raw['name']?.toString() ?? '',
            name: raw['name']?.toString() ?? 'Unnamed Source',
            lang: raw['lang']?.toString() ?? 'en',
            version: raw['version']?.toString() ?? '1.0.0',
            iconUrl: raw['iconUrl']?.toString() ?? '',
            backend: raw['managerId']?.toString() ?? 'mangayomi',
            isNsfw: raw['isNsfw'] == true || raw['isNsfw'] == 1,
            repoUrl: repoUrl,
            pkgUrl: raw['sourceCodeUrl']?.toString(),
          ),
        );
      }
    }
    return entries;
  }
}
