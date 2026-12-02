import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';

import 'models.dart';

/// Unified series summary returned by extensions and merged by the Deduplicator.
class SeriesCandidate {
  const SeriesCandidate({
    required this.sourceId,
    required this.sourceName,
    required this.seriesUrl,
    required this.title,
    this.coverUrl,
    this.description,
    this.format = ContentFormat.manga,
    this.genres = const [],
    this.synonyms = const [],
  });

  final String sourceId;
  final String sourceName;
  final String seriesUrl;
  final String title;
  final String? coverUrl;
  final String? description;
  final ContentFormat format;
  final List<String> genres;
  final List<String> synonyms;

  SeriesCandidate copyWith({
    String? coverUrl,
    String? description,
    ContentFormat? format,
    List<String>? genres,
    List<String>? synonyms,
  }) =>
      SeriesCandidate(
        sourceId: sourceId,
        sourceName: sourceName,
        seriesUrl: seriesUrl,
        title: title,
        coverUrl: coverUrl ?? this.coverUrl,
        description: description ?? this.description,
        format: format ?? this.format,
        genres: genres ?? this.genres,
        synonyms: synonyms ?? this.synonyms,
      );
}

class CanonicalSeriesGroup {
  const CanonicalSeriesGroup({
    required this.canonicalId,
    required this.title,
    required this.normalizedTitle,
    required this.format,
    required this.sources,
    this.coverUrl,
    this.description,
    this.genres = const [],
    this.synonyms = const [],
  });

  final String canonicalId;
  final String title;
  final String normalizedTitle;
  final ContentFormat format;
  final List<SeriesCandidate> sources;
  final String? coverUrl;
  final String? description;
  final List<String> genres;
  final List<String> synonyms;
}

/// 3-step Deduplicator & Canonical Matcher (Section 6.2):
/// 1. Normalize: lowercase, strip punctuation/brackets, remove common release tags.
/// 2. Match: Jaro-Winkler similarity >= 0.88 across normalized titles & synonyms.
/// 3. Group: Merge matches under a single deterministic canonicalId.
class SeriesDeduplicator {
  SeriesDeduplicator({this.similarityThreshold = 0.88});

  final double similarityThreshold;

  static final RegExp _bracketTagsPattern = RegExp(
    r'[\(\[\{][^\)\]\}]*(official|color|colored|full color|uncensored|digital|remastered|webtoon|manga|manhwa|manhua|comic|raw|tapas|tappytoon|viz)[^\)\]\}]*[\)\]\}]',
    caseSensitive: false,
  );
  static final RegExp _standaloneTagPattern = RegExp(
    r'\b(official|webtoon|manga|manhwa|manhua|colored|full\s+color)\b',
    caseSensitive: false,
  );
  static final RegExp _punctuationPattern = RegExp(r'[^\p{L}\p{N}\s]+', unicode: true);
  static final RegExp _whitespacePattern = RegExp(r'\s+');

  /// Step 1: Normalize title for canonical comparison.
  static String normalizeTitle(String raw) {
    var cleaned = raw.trim();
    cleaned = cleaned.replaceAll(_bracketTagsPattern, ' ');
    cleaned = cleaned.replaceAll(_standaloneTagPattern, ' ');
    cleaned = cleaned.toLowerCase();
    cleaned = cleaned.replaceAll(_punctuationPattern, ' ');
    cleaned = cleaned.replaceAll(_whitespacePattern, ' ').trim();
    return cleaned.isEmpty ? raw.toLowerCase().trim() : cleaned;
  }

  /// Deterministic canonical ID derived from normalized primary title.
  static String computeCanonicalId(String normalizedTitle) {
    final digest = sha1.convert(utf8.encode('komico::$normalizedTitle'));
    return 'k_${digest.toString().substring(0, 16)}';
  }

  /// Step 2: Jaro-Winkler similarity in [0.0, 1.0].
  static double jaroWinkler(String a, String b) {
    if (a == b) return 1.0;
    if (a.isEmpty || b.isEmpty) return 0.0;

    final maxDist = (math.max(a.length, b.length) ~/ 2) - 1;
    final matchWindow = math.max(0, maxDist);

    final aMatches = List<bool>.filled(a.length, false);
    final bMatches = List<bool>.filled(b.length, false);

    var matches = 0;
    for (var i = 0; i < a.length; i++) {
      final start = math.max(0, i - matchWindow);
      final end = math.min(i + matchWindow + 1, b.length);
      for (var j = start; j < end; j++) {
        if (bMatches[j] || a[i] != b[j]) continue;
        aMatches[i] = true;
        bMatches[j] = true;
        matches++;
        break;
      }
    }

    if (matches == 0) return 0.0;

    var transpositions = 0;
    var k = 0;
    for (var i = 0; i < a.length; i++) {
      if (!aMatches[i]) continue;
      while (!bMatches[k]) {
        k++;
      }
      if (a[i] != b[k]) transpositions++;
      k++;
    }

    final m = matches.toDouble();
    final jaro = (m / a.length + m / b.length + (m - transpositions / 2.0) / m) / 3.0;

    var prefix = 0;
    final maxPrefix = math.min(4, math.min(a.length, b.length));
    for (var i = 0; i < maxPrefix; i++) {
      if (a[i] == b[i]) {
        prefix++;
      } else {
        break;
      }
    }

    return jaro + (prefix * 0.1 * (1.0 - jaro));
  }

  /// Step 3: Deduplicate and merge matching series candidates under one canonical card.
  List<CanonicalSeriesGroup> deduplicate(List<SeriesCandidate> candidates) {
    final buckets = <_MutableGroup>[];

    for (final candidate in candidates) {
      final normTitle = normalizeTitle(candidate.title);
      final normSynonyms = candidate.synonyms.map(normalizeTitle).where((s) => s.isNotEmpty).toSet();
      final candidateKeys = {normTitle, ...normSynonyms};

      _MutableGroup? matchedBucket;
      for (final bucket in buckets) {
        if (_matchesBucket(candidateKeys, bucket.normalizedKeys)) {
          matchedBucket = bucket;
          break;
        }
      }

      if (matchedBucket != null) {
        final alreadyHasSource = matchedBucket.sources.any(
          (s) => s.sourceId == candidate.sourceId && s.seriesUrl == candidate.seriesUrl,
        );
        if (!alreadyHasSource) {
          matchedBucket.sources.add(candidate);
        }
        matchedBucket.normalizedKeys.addAll(candidateKeys);
        matchedBucket.synonyms.addAll(candidate.synonyms);
        matchedBucket.genres.addAll(candidate.genres);
        if ((matchedBucket.coverUrl == null || matchedBucket.coverUrl!.isEmpty) &&
            (candidate.coverUrl != null && candidate.coverUrl!.isNotEmpty)) {
          matchedBucket.coverUrl = candidate.coverUrl;
        }
        if ((matchedBucket.description == null || matchedBucket.description!.isEmpty) &&
            (candidate.description != null && candidate.description!.isNotEmpty)) {
          matchedBucket.description = candidate.description;
        }
      } else {
        buckets.add(
          _MutableGroup(
            canonicalId: computeCanonicalId(normTitle),
            title: candidate.title,
            normalizedTitle: normTitle,
            format: candidate.format,
            coverUrl: candidate.coverUrl,
            description: candidate.description,
            sources: [candidate],
            normalizedKeys: candidateKeys,
            genres: candidate.genres.toSet(),
            synonyms: candidate.synonyms.toSet(),
          ),
        );
      }
    }

    return buckets
        .map(
          (b) => CanonicalSeriesGroup(
            canonicalId: b.canonicalId,
            title: b.title,
            normalizedTitle: b.normalizedTitle,
            format: b.format,
            sources: List.unmodifiable(b.sources),
            coverUrl: b.coverUrl,
            description: b.description,
            genres: b.genres.toList(),
            synonyms: b.synonyms.toList(),
          ),
        )
        .toList();
  }

  bool _matchesBucket(Set<String> candidateKeys, Set<String> bucketKeys) {
    for (final a in candidateKeys) {
      for (final b in bucketKeys) {
        if (a == b) return true;
        if (jaroWinkler(a, b) >= similarityThreshold) return true;
      }
    }
    return false;
  }
}

class _MutableGroup {
  _MutableGroup({
    required this.canonicalId,
    required this.title,
    required this.normalizedTitle,
    required this.format,
    required this.sources,
    required this.normalizedKeys,
    required this.genres,
    required this.synonyms,
    this.coverUrl,
    this.description,
  });

  final String canonicalId;
  final String title;
  final String normalizedTitle;
  final ContentFormat format;
  final List<SeriesCandidate> sources;
  final Set<String> normalizedKeys;
  final Set<String> genres;
  final Set<String> synonyms;
  String? coverUrl;
  String? description;
}
