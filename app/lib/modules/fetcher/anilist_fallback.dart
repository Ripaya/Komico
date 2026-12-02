import 'package:dio/dio.dart';

import '../manager/models.dart';
import 'extension_source.dart';

class AniListMetadata {
  const AniListMetadata({
    required this.id,
    required this.title,
    this.coverUrl,
    this.description,
    this.format = ContentFormat.manga,
    this.genres = const [],
    this.synonyms = const [],
  });

  final int id;
  final String title;
  final String? coverUrl;
  final String? description;
  final ContentFormat format;
  final List<String> genres;
  final List<String> synonyms;
}

/// Strictly read-only AniList GraphQL metadata fallback (Section 6.1).
/// Never implements AniList OAuth, account tracking, or list syncing.
/// Triggered ONLY when an installed extension returns missing cover, description,
/// format, or genres.
class AniListMetadataFallback {
  AniListMetadataFallback({required this.buildConfig, Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 12),
              ),
            );

  final KomicoBuildConfig buildConfig;
  final Dio _dio;
  final Map<String, AniListMetadata?> _memoryCache = {};

  static const String _graphqlEndpoint = 'https://graphql.anilist.co';
  static const String _query = r'''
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
''';

  bool needsFallback({
    String? coverUrl,
    String? description,
    List<String> genres = const [],
  }) {
    final missingCover = coverUrl == null || coverUrl.trim().isEmpty || !coverUrl.startsWith('http');
    final missingDesc = description == null || description.trim().isEmpty;
    final missingGenres = genres.isEmpty;
    return missingCover || missingDesc || missingGenres;
  }

  Future<SeriesItem> enrichSeriesItemIfNeeded(SeriesItem item) async {
    if (!needsFallback(coverUrl: item.coverUrl, description: item.description, genres: item.genres)) {
      return item;
    }
    final meta = await fetchByTitle(item.title);
    if (meta == null) return item;
    return item.copyWith(
      coverUrl: (item.coverUrl == null || item.coverUrl!.isEmpty) ? meta.coverUrl : item.coverUrl,
      description: (item.description == null || item.description!.isEmpty) ? meta.description : item.description,
      genres: item.genres.isEmpty ? meta.genres : item.genres,
      synonyms: item.synonyms.isEmpty ? meta.synonyms : item.synonyms,
      format: item.format == ContentFormat.manga ? meta.format : item.format,
    );
  }

  Future<SeriesDetail> enrichSeriesDetailIfNeeded(SeriesDetail detail) async {
    if (!needsFallback(
      coverUrl: detail.coverUrl,
      description: detail.description,
      genres: detail.genres,
    )) {
      return detail;
    }
    final meta = await fetchByTitle(detail.title);
    if (meta == null) return detail;
    return detail.copyWith(
      coverUrl: (detail.coverUrl == null || detail.coverUrl!.isEmpty) ? meta.coverUrl : detail.coverUrl,
      description: (detail.description == null || detail.description!.isEmpty)
          ? meta.description
          : detail.description,
      genres: detail.genres.isEmpty ? meta.genres : detail.genres,
      synonyms: detail.synonyms.isEmpty ? meta.synonyms : detail.synonyms,
      format: detail.format == ContentFormat.manga ? meta.format : detail.format,
    );
  }

  Future<AniListMetadata?> fetchByTitle(String rawTitle) async {
    final queryKey = rawTitle.trim().toLowerCase();
    if (queryKey.isEmpty) return null;
    if (_memoryCache.containsKey(queryKey)) return _memoryCache[queryKey];

    // 1. Direct silent POST to AniList GraphQL endpoint.
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        _graphqlEndpoint,
        data: {
          'query': _query,
          'variables': {'search': rawTitle.trim()},
        },
        options: Options(headers: {'Content-Type': 'application/json', 'Accept': 'application/json'}),
      );
      final media = (response.data?['data'] as Map<String, dynamic>?)?['Media'] as Map<String, dynamic>?;
      if (media != null) {
        final parsed = _parseMedia(media, rawTitle);
        _memoryCache[queryKey] = parsed;
        return parsed;
      }
    } catch (_) {
      // 2. Resilient fallback to Komico Companion Service read-only cache if direct AniList is rate-limited.
      try {
        final proxy = await _dio.get<Map<String, dynamic>>(
          '${buildConfig.serviceBaseUrl}/api/v1/metadata/anilist',
          queryParameters: {'q': rawTitle.trim()},
        );
        final media = proxy.data?['media'] as Map<String, dynamic>?;
        if (media != null) {
          final parsed = _parseMedia(media, rawTitle);
          _memoryCache[queryKey] = parsed;
          return parsed;
        }
      } catch (_) {}
    }

    _memoryCache[queryKey] = null;
    return null;
  }

  AniListMetadata _parseMedia(Map<String, dynamic> media, String fallbackTitle) {
    final titles = (media['title'] as Map<String, dynamic>?) ?? {};
    final cover = (media['coverImage'] as Map<String, dynamic>?) ?? {};
    final genres = ((media['genres'] as List<dynamic>?) ?? const []).map((e) => e.toString()).toList();
    final synonyms = <String>{
      if (titles['romaji'] != null) titles['romaji'].toString(),
      if (titles['english'] != null) titles['english'].toString(),
      if (titles['native'] != null) titles['native'].toString(),
      ...((media['synonyms'] as List<dynamic>?) ?? const []).map((e) => e.toString()),
    }.toList();

    return AniListMetadata(
      id: (media['id'] as num?)?.toInt() ?? 0,
      title: (titles['english'] ?? titles['romaji'] ?? fallbackTitle).toString(),
      coverUrl: (cover['extraLarge'] ?? cover['large'])?.toString(),
      description: media['description']?.toString(),
      format: _mapFormat(media['format']?.toString(), genres),
      genres: genres,
      synonyms: synonyms,
    );
  }

  ContentFormat _mapFormat(String? aniFormat, List<String> genres) {
    final joined = '${aniFormat ?? ''} ${genres.join(' ')}'.toLowerCase();
    if (joined.contains('webtoon')) return ContentFormat.webtoon;
    if (joined.contains('manhwa')) return ContentFormat.manhwa;
    if (joined.contains('manhua')) return ContentFormat.manhua;
    if (joined.contains('comic')) return ContentFormat.comic;
    return ContentFormat.manga;
  }
}
