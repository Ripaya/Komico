import 'dart:math';

import 'package:dio/dio.dart';

import '../database/models.dart';

/// MyAnimeList API v2 PKCE + Jikan unauthenticated fallback (Section 8.1).
class MalPkceClient {
  static const String clientId =
      String.fromEnvironment('MAL_CLIENT_ID', defaultValue: '');
  final Dio dio;
  String? accessToken;

  MalPkceClient({required this.dio, this.accessToken});

  static ({String verifier, Uri authorizeUri}) buildPkceAuthFlow({
    String redirectUri = 'komara://auth/mal',
  }) {
    final rng = Random.secure();
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final verifier =
        List.generate(64, (_) => chars[rng.nextInt(chars.length)]).join();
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
