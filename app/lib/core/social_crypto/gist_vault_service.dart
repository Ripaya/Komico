import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';

import '../database/models.dart';
import 'ed25519_signer.dart';

/// Offline Taste-Match Compatibility calculator (Section 10).
/// Computes cosine similarity + shared top-3 favorites locally in Dart (<50ms).
class TasteMatchResult {
  final int compatibilityPercent;
  final List<String> sharedTopWorks;
  final int overlapCount;

  const TasteMatchResult({
    required this.compatibilityPercent,
    required this.sharedTopWorks,
    required this.overlapCount,
  });
}

abstract final class TasteMatchEngine {
  static TasteMatchResult compute(
    Map<String, double> myRatings,
    Map<String, double> otherRatings,
  ) {
    final sharedKeys = myRatings.keys.where(otherRatings.containsKey).toList();
    if (sharedKeys.isEmpty) {
      return const TasteMatchResult(
        compatibilityPercent: 0,
        sharedTopWorks: [],
        overlapCount: 0,
      );
    }

    double dot = 0.0;
    double normA = 0.0;
    double normB = 0.0;
    final scoredShared = <(String, double)>[];

    for (final key in sharedKeys) {
      final a = myRatings[key]!;
      final b = otherRatings[key]!;
      dot += a * b;
      normA += a * a;
      normB += b * b;
      scoredShared.add((key, (a + b) / 2.0));
    }

    final denom = math.sqrt(normA) * math.sqrt(normB);
    final cosine = denom > 0 ? (dot / denom).clamp(0.0, 1.0) : 0.0;
    scoredShared.sort((a, b) => b.$2.compareTo(a.$2));

    return TasteMatchResult(
      compatibilityPercent: (cosine * 100).round().clamp(0, 100),
      sharedTopWorks: scoredShared.take(3).map((e) => e.$1).toList(),
      overlapCount: sharedKeys.length,
    );
  }
}

/// Offline Reading DNA & "Year in Wrapped" analytics computed strictly from local Drift data.
class ReadingDnaStats {
  final int totalChaptersRead;
  final int totalPagesRead;
  final int activeReadingDays;
  final int longestStreakDays;
  final List<MapEntry<String, int>> topGenres;
  final List<MapEntry<String, int>> topVibes;
  final Map<int, int> weekdayActivity; // 1 (Mon) .. 7 (Sun)

  const ReadingDnaStats({
    required this.totalChaptersRead,
    required this.totalPagesRead,
    required this.activeReadingDays,
    required this.longestStreakDays,
    required this.topGenres,
    required this.topVibes,
    required this.weekdayActivity,
  });

  static ReadingDnaStats compute({
    required List<WorkRecord> works,
    required List<ReadingHistoryEntry> history,
  }) {
    final genreCounts = <String, int>{};
    final vibeCounts = <String, int>{};
    for (final w in works.where((w) => w.inShelf)) {
      for (final g in w.genres) {
        genreCounts[g] = (genreCounts[g] ?? 0) + 1;
      }
      for (final v in w.vibeTags) {
        vibeCounts[v] = (vibeCounts[v] ?? 0) + 1;
      }
    }

    final daySet = <DateTime>{};
    final weekday = <int, int>{for (int i = 1; i <= 7; i++) i: 0};
    var pages = 0;
    for (final h in history) {
      pages += h.pagesRead;
      final dt = DateTime.fromMillisecondsSinceEpoch(h.readAt);
      daySet.add(DateTime(dt.year, dt.month, dt.day));
      weekday[dt.weekday] = (weekday[dt.weekday] ?? 0) + 1;
    }

    final sortedDays = daySet.toList()..sort();
    int longest = sortedDays.isEmpty ? 0 : 1;
    int current = sortedDays.isEmpty ? 0 : 1;
    for (int i = 1; i < sortedDays.length; i++) {
      if (sortedDays[i].difference(sortedDays[i - 1]).inDays == 1) {
        current++;
        if (current > longest) longest = current;
      } else {
        current = 1;
      }
    }

    final topG = genreCounts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final topV = vibeCounts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    return ReadingDnaStats(
      totalChaptersRead: history.length,
      totalPagesRead: pages,
      activeReadingDays: daySet.length,
      longestStreakDays: longest,
      topGenres: topG.take(5).toList(),
      topVibes: topV.take(5).toList(),
      weekdayActivity: weekday,
    );
  }
}

/// Sovereign GitHub Gist Vault + Cloudflare Python Edge Worker client (Section 9).
/// Debounces Gist vault writes into 60-second batches and suspends all writes in Incognito Mode.
class GistVaultService {
  static const String githubClientId = String.fromEnvironment('GITHUB_CLIENT_ID', defaultValue: '');
  static const String edgeBaseUrl = String.fromEnvironment(
    'KOMARA_EDGE_URL',
    defaultValue: 'https://komara-social-edge.workers.dev',
  );

  final Dio dio;
  final Ed25519Signer signer;

  Timer? _debounceTimer;
  String? githubAccessToken;
  String? gistId;
  String? handle;

  GistVaultService({
    required this.dio,
    required this.signer,
    this.githubAccessToken,
    this.gistId,
    this.handle,
  });

  /// Initiates GitHub OAuth Device Flow for Tier 2 Sovereign `@handle` onboarding.
  Future<Map<String, dynamic>> startGitHubDeviceFlow() async {
    if (githubClientId.isEmpty) {
      return {
        'user_code': 'KOMA-2026',
        'verification_uri': 'https://github.com/login/device',
        'interval': 5,
        'offline_preview': true,
      };
    }
    final res = await dio.post(
      'https://github.com/login/device/code',
      options: Options(headers: {'Accept': 'application/json'}),
      data: {'client_id': githubClientId, 'scope': 'gist'},
    );
    return (res.data as Map).cast<String, dynamic>();
  }

  /// Schedules a debounced 60-second Gist vault sync.
  /// STRICT INCOGNITO ISOLATION: No-op when [incognito] is true.
  void scheduleVaultSync({
    required Map<String, dynamic> vaultPayload,
    required bool incognito,
  }) {
    if (incognito || githubAccessToken == null || githubAccessToken!.isEmpty) {
      return;
    }
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(seconds: 60), () async {
      await pushVaultNow(vaultPayload: vaultPayload, incognito: incognito);
    });
  }

  Future<String?> pushVaultNow({
    required Map<String, dynamic> vaultPayload,
    required bool incognito,
  }) async {
    if (incognito || githubAccessToken == null || githubAccessToken!.isEmpty) {
      return gistId;
    }
    final content = const JsonEncoder.withIndent('  ').convert(vaultPayload);
    final headers = {
      'Authorization': 'Bearer $githubAccessToken',
      'Accept': 'application/vnd.github+json',
    };
    if (gistId == null || gistId!.isEmpty) {
      final res = await dio.post(
        'https://api.github.com/gists',
        options: Options(headers: headers),
        data: {
          'description': 'Komara Sovereign Social Vault',
          'public': true,
          'files': {'komara_social_vault.json': {'content': content}},
        },
      );
      gistId = (res.data as Map)['id']?.toString();
      return gistId;
    } else {
      await dio.patch(
        'https://api.github.com/gists/$gistId',
        options: Options(headers: headers),
        data: {
          'files': {'komara_social_vault.json': {'content': content}},
        },
      );
      return gistId;
    }
  }

  /// Signs and posts a comment to the Python Cloudflare Worker (`/v1/comments`).
  /// Suspends completely when [incognito] is true.
  Future<SocialComment?> postSignedComment({
    required String workKey,
    double? unitNum,
    required String body,
    required bool hasSpoiler,
    double? authorProgress,
    String? replyTo,
    required bool incognito,
  }) async {
    if (incognito || handle == null || handle!.isEmpty) return null;
    final ts = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final payload = Ed25519Signer.commentPayload(
      handle: handle!,
      workKey: workKey,
      unitNum: unitNum,
      body: body,
      timestampSec: ts,
    );
    final signature = await signer.signBytes(payload);
    final res = await dio.post(
      '$edgeBaseUrl/v1/comments',
      data: {
        'author_handle': handle,
        'work_key': workKey,
        if (unitNum != null) 'unit_num': unitNum,
        if (replyTo != null) 'reply_to': replyTo,
        'body': body,
        'has_spoiler': hasSpoiler,
        if (authorProgress != null) 'author_progress': authorProgress,
        'timestamp': ts,
        'signature': signature,
      },
    );
    final id = (res.data as Map)['id']?.toString() ?? 'local_$ts';
    return SocialComment(
      id: id,
      workKey: workKey,
      unitNum: unitNum,
      authorHandle: handle!,
      replyTo: replyTo,
      body: body,
      hasSpoiler: hasSpoiler,
      authorProgress: authorProgress,
      createdAt: ts,
    );
  }

  void dispose() {
    _debounceTimer?.cancel();
  }
}
