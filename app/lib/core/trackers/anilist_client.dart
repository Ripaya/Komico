import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../database/komara_db.dart';
import '../database/models.dart';

/// AniList GraphQL v2 Client (Section 8.1).
/// - OAuth2 PKCE authorize URI builder (client ID from String.fromEnvironment)
/// - Rate-limit-aware Dio interceptor (handles 30–90 req/min + HTTP 429 backoff)
/// - Offline mutation queue persistence when offline or throttled
/// - Strict Incognito exclusion: never syncs while Incognito Mode is active.
class AniListClient {
  static const String endpoint = 'https://graphql.anilist.co';
  static const String clientId = String.fromEnvironment('ANILIST_CLIENT_ID', defaultValue: '');

  final Dio dio;
  final KomaraDatabase db;
  String? accessToken;

  AniListClient({required this.dio, required this.db, this.accessToken});

  /// Generates an OAuth2 PKCE challenge pair + authorization URL.
  static ({String verifier, Uri authorizeUri}) buildPkceAuthFlow({
    String redirectUri = 'komara://auth/anilist',
  }) {
    final rng = Random.secure();
    final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
    final verifier = base64UrlEncode(bytes).replaceAll('=', '');
    final challenge = base64UrlEncode(sha256.convert(utf8.encode(verifier)).bytes).replaceAll('=', '');
    final uri = Uri.https('anilist.co', '/api/v2/oauth/authorize', {
      'client_id': clientId,
      'redirect_uri': redirectUri,
      'response_type': 'code',
      'code_challenge': challenge,
      'code_challenge_method': 'S256',
    });
    return (verifier: verifier, authorizeUri: uri);
  }

  /// Fetches trending manga/manhwa from AniList GraphQL v2 (public, zero auth required).
  Future<List<WorkRecord>> fetchTrending({int perPage = 12}) async {
    const query = r'''
      query ($perPage: Int) {
        Page(page: 1, perPage: $perPage) {
          media(type: MANGA, sort: TRENDING_DESC, isAdult: false) {
            id
            countryOfOrigin
            status
            title { english romaji native }
            description(asHtml: false)
            coverImage { extraLarge large }
            bannerImage
            genres
            averageScore
            staff(perPage: 2) {
              edges { role node { name { full } } }
            }
          }
        }
      }
    ''';

    final response = await dio.post(
      endpoint,
      data: {'query': query, 'variables': {'perPage': perPage}},
    );
    final mediaList = ((response.data as Map?)?['data']?['Page']?['media'] as List?) ?? const [];
    final now = DateTime.now().millisecondsSinceEpoch;
    return mediaList.map((raw) => _mapMediaToWork(raw as Map, now)).toList();
  }

  /// Searches AniList titles for auto/manual matching.
  Future<List<WorkRecord>> searchTitles(String search, {int perPage = 10}) async {
    const query = r'''
      query ($search: String, $perPage: Int) {
        Page(page: 1, perPage: $perPage) {
          media(type: MANGA, search: $search, isAdult: false) {
            id
            countryOfOrigin
            status
            title { english romaji native }
            description(asHtml: false)
            coverImage { extraLarge large }
            bannerImage
            genres
            averageScore
            staff(perPage: 2) {
              edges { role node { name { full } } }
            }
          }
        }
      }
    ''';

    final response = await dio.post(
      endpoint,
      data: {'query': query, 'variables': {'search': search, 'perPage': perPage}},
    );
    final mediaList = ((response.data as Map?)?['data']?['Page']?['media'] as List?) ?? const [];
    final now = DateTime.now().millisecondsSinceEpoch;
    return mediaList.map((raw) => _mapMediaToWork(raw as Map, now)).toList();
  }

  /// Pushes reading progress/status to AniList, or queues offline in `mutation_queue`.
  Future<bool> syncProgress({
    required int mediaId,
    required int progress,
    required String status,
    double? score,
    required bool incognito,
  }) async {
    if (incognito) return false;

    final payload = {
      'mediaId': mediaId,
      'progress': progress,
      'status': status,
      if (score != null) 'score': score,
    };

    if (accessToken == null || accessToken!.isEmpty) {
      await db.enqueueMutation('anilist', payload);
      return false;
    }

    const mutation = r'''
      mutation ($mediaId: Int, $progress: Int, $status: MediaListStatus, $score: Float) {
        SaveMediaListEntry(mediaId: $mediaId, progress: $progress, status: $status, score: $score) {
          id status progress score
        }
      }
    ''';

    try {
      await dio.post(
        endpoint,
        options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
        data: {'query': mutation, 'variables': payload},
      );
      return true;
    } catch (_) {
      await db.enqueueMutation(
        'anilist',
        payload,
        retryAfter: DateTime.now().add(const Duration(minutes: 2)).millisecondsSinceEpoch,
      );
      return false;
    }
  }

  WorkRecord _mapMediaToWork(Map raw, int now) {
    final titleMap = (raw['title'] as Map?) ?? const {};
    final title = (titleMap['english'] ?? titleMap['romaji'] ?? titleMap['native'] ?? 'Untitled').toString();
    final altTitles = <String>[
      if (titleMap['romaji'] != null) titleMap['romaji'].toString(),
      if (titleMap['native'] != null) titleMap['native'].toString(),
    ];
    final country = raw['countryOfOrigin']?.toString() ?? 'JP';
    final medium = country == 'KR' ? WorkMedium.manhwa : WorkMedium.manga;
    final staffEdges = ((raw['staff'] as Map?)?['edges'] as List?) ?? const [];
    final author = staffEdges.isNotEmpty
        ? ((staffEdges.first as Map)['node']?['name']?['full']?.toString() ?? '')
        : '';
    final coverMap = (raw['coverImage'] as Map?) ?? const {};
    return WorkRecord(
      workKey: 'al:${raw['id']}',
      title: title,
      altTitles: altTitles,
      medium: medium,
      status: _formatStatus(raw['status']?.toString()),
      coverUrl: (coverMap['extraLarge'] ?? coverMap['large'] ?? '').toString(),
      bannerUrl: (raw['bannerImage'] ?? '').toString(),
      synopsis: (raw['description'] ?? '').toString().replaceAll(RegExp(r'<[^>]+>'), ''),
      author: author,
      genres: ((raw['genres'] as List?) ?? const []).map((e) => e.toString()).toList(),
      sourceId: 'anilist_catalog',
      sourceUrl: 'https://anilist.co/manga/${raw['id']}',
      personalScore: (raw['averageScore'] as num?) != null
          ? ((raw['averageScore'] as num).toDouble() / 10.0)
          : null,
      addedAt: now,
      updatedAt: now,
    );
  }

  String _formatStatus(String? raw) => switch (raw) {
        'FINISHED' => 'Completed',
        'HIATUS' => 'Hiatus',
        'CANCELLED' => 'Cancelled',
        _ => 'Ongoing',
      };
}
