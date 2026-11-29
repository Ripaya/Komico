import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';

import '../database/models.dart';

/// MyAnimeList API v2 PKCE + Jikan unauthenticated fallback (Section 8.1).
class MalPkceClient {
  static const String clientId = String.fromEnvironment('MAL_CLIENT_ID', defaultValue: '');
  final Dio dio;
  String? accessToken;

  MalPkceClient({required this.dio, this.accessToken});

  static ({String verifier, Uri authorizeUri}) buildPkceAuthFlow({
    String redirectUri = 'komara://auth/mal',
  }) {
    final rng = Random.secure();
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final verifier = List.generate(64, (_) => chars[rng.nextInt(chars.length)]).join();
    final uri = Uri.https('myanimelist.net', '/v1/oauth2/authorize', {
      'response_type': 'code',
      'client_id': clientId,
      'code_challenge': verifier, // MAL v2 uses plain PKCE challenge
      'code_challenge_method': 'plain',
      'redirect_uri': redirectUri,
    });
    return (verifier: verifier, authorizeUri: uri);
  }

  /// Unauthenticated Jikan v4 metadata search fallback.
  Future<List<WorkRecord>> searchJikan(String query) async {
    final res = await dio.get(
      'https://api.jikan.moe/v4/manga',
      queryParameters: {'q': query, 'limit': 10, 'sfw': true},
    );
    final list = ((res.data as Map?)?['data'] as List?) ?? const [];
    final now = DateTime.now().millisecondsSinceEpoch;
    return list.map((raw) {
      final m = raw as Map;
      final type = (m['type'] ?? '').toString().toLowerCase();
      return WorkRecord(
        workKey: 'mal:${m['mal_id']}',
        title: (m['title'] ?? 'Untitled').toString(),
        medium: type == 'manhwa' ? WorkMedium.manhwa : WorkMedium.manga,
        status: (m['status'] ?? 'Ongoing').toString(),
        coverUrl: (m['images']?['jpg']?['large_image_url'] ?? '').toString(),
        synopsis: (m['synopsis'] ?? '').toString(),
        sourceId: 'jikan_mal',
        sourceUrl: (m['url'] ?? '').toString(),
        personalScore: (m['score'] as num?)?.toDouble(),
        addedAt: now,
        updatedAt: now,
      );
    }).toList();
  }
}

/// MangaDex public metadata & Kitsu secondary tracker adapter.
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
        title: (titles['en'] ?? titles.values.firstOrNull ?? 'Untitled').toString(),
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

/// ComicVine / OpenLibrary Western Comics adapter (Section 8.1).
/// Maps Western comic runs, issues, creators, and ISBNs into unified `WorkRecord`.
class ComicVineClient {
  static const String apiKey = String.fromEnvironment('COMICVINE_API_KEY', defaultValue: '');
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
        coverUrl: coverId != null ? 'https://covers.openlibrary.org/b/id/$coverId-L.jpg' : '',
        author: ((m['author_name'] as List?)?.firstOrNull ?? '').toString(),
        sourceId: 'openlibrary_meta',
        sourceUrl: 'https://openlibrary.org${m['key'] ?? ''}',
        addedAt: now,
        updatedAt: now,
      );
    }).toList();
  }
}
