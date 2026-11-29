import 'package:dio/dio.dart';

import '../database/models.dart';

export 'comicvine_client.dart';
export 'mal_pkce_client.dart';

/// MangaDex public metadata & Kitsu secondary tracker adapter (Section 8.1).
class MangaDexAndKitsuClient {
  final Dio dio;
  MangaDexAndKitsuClient({required this.dio});

  Future<List<WorkRecord>> searchMangaDex(String title) async {
    final res = await dio.get(
      'https://api.mangadex.org/manga',
      queryParameters: {'title': title, 'limit': 10, 'contentRating[]': 'safe'},
    );
    final list = ((res.data as Map?)?['data'] as List?) ?? const [];
    final now = DateTime.now().millisecondsSinceEpoch;
    return list.map((raw) {
      final m = raw as Map;
      final attrs = (m['attributes'] as Map?) ?? const {};
      final titles = (attrs['title'] as Map?) ?? const {};
      final desc = (attrs['description'] as Map?) ?? const {};
      final lang = attrs['originalLanguage']?.toString() ?? 'ja';
      return WorkRecord(
        workKey: 'md:${m['id']}',
        title: (titles['en'] ?? titles.values.firstOrNull ?? 'Untitled')
            .toString(),
        medium: lang == 'ko' ? WorkMedium.manhwa : WorkMedium.manga,
        status: (attrs['status'] ?? 'ongoing').toString(),
        synopsis: (desc['en'] ?? '').toString(),
        sourceId: 'mangadex_meta',
        sourceUrl: 'https://mangadex.org/title/${m['id']}',
        addedAt: now,
        updatedAt: now,
      );
    }).toList();
  }

  Future<List<WorkRecord>> searchKitsu(String query) async {
    final res = await dio.get(
      'https://kitsu.io/api/edge/manga',
      queryParameters: {'filter[text]': query, 'page[limit]': 10},
    );
    final list = ((res.data as Map?)?['data'] as List?) ?? const [];
    final now = DateTime.now().millisecondsSinceEpoch;
    return list.map((raw) {
      final m = raw as Map;
      final attrs = (m['attributes'] as Map?) ?? const {};
      return WorkRecord(
        workKey: 'kitsu:${m['id']}',
        title: (attrs['canonicalTitle'] ?? 'Untitled').toString(),
        medium: WorkMedium.manga,
        status: (attrs['status'] ?? 'current').toString(),
        coverUrl: (attrs['posterImage']?['large'] ?? '').toString(),
        synopsis: (attrs['synopsis'] ?? '').toString(),
        sourceId: 'kitsu_meta',
        sourceUrl: 'https://kitsu.io/manga/${m['id']}',
        addedAt: now,
        updatedAt: now,
      );
    }).toList();
  }
}
