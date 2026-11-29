import 'dart:convert';

import 'package:dio/dio.dart';

import '../database/models.dart';

/// ComicVine / OpenLibrary Western Comics adapter (Section 8.1).
/// Maps Western comic runs, issues, creators, and ISBNs into unified `WorkRecord`.
class ComicVineClient {
  static const String apiKey =
      String.fromEnvironment('COMICVINE_API_KEY', defaultValue: '');
  final Dio dio;

  ComicVineClient({required this.dio});

  Future<List<WorkRecord>> searchComics(String query) async {
    if (apiKey.isNotEmpty) {
      final res = await dio.get(
        'https://comicvine.gamespot.com/api/search/',
        queryParameters: {
          'api_key': apiKey,
          'format': 'json',
          'resources': 'volume',
          'query': query,
          'limit': 10,
        },
      );
      final list = ((res.data as Map?)?['results'] as List?) ?? const [];
      final now = DateTime.now().millisecondsSinceEpoch;
      return list.map((raw) {
        final m = raw as Map;
        return WorkRecord(
          workKey: 'cv:4050-${m['id']}',
          title: (m['name'] ?? 'Untitled Comic').toString(),
          medium: WorkMedium.westernComic,
          status: 'Run',
          coverUrl: (m['image']?['medium_url'] ?? '').toString(),
          synopsis: (m['deck'] ?? '').toString(),
          author: (m['publisher']?['name'] ?? '').toString(),
          sourceId: 'comicvine_meta',
          sourceUrl: (m['site_detail_url'] ?? '').toString(),
          addedAt: now,
          updatedAt: now,
        );
      }).toList();
    }

    // Zero-key OpenLibrary fallback for graphic novels & comic ISBNs
    final res = await dio.get(
      'https://openlibrary.org/search.json',
      queryParameters: {'q': '$query comics', 'limit': 10},
    );
    final raw = res.data is String ? jsonDecode(res.data as String) : res.data;
    final docs = ((raw as Map?)?['docs'] as List?) ?? const [];
    final now = DateTime.now().millisecondsSinceEpoch;
    return docs.map((d) {
      final m = d as Map;
      final coverId = m['cover_i'];
      final key = (m['key'] ?? '').toString().replaceAll('/', '_');
      return WorkRecord(
        workKey: 'ol:$key',
        title: (m['title'] ?? 'Untitled Comic').toString(),
        medium: WorkMedium.westernComic,
        status: 'Run',
        coverUrl: coverId != null
            ? 'https://covers.openlibrary.org/b/id/$coverId-L.jpg'
            : '',
        author: ((m['author_name'] as List?)?.firstOrNull ?? '').toString(),
        sourceId: 'openlibrary_meta',
        sourceUrl: 'https://openlibrary.org${m['key'] ?? ''}',
        addedAt: now,
        updatedAt: now,
      );
    }).toList();
  }
}
