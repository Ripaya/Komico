import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:xml/xml.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart' as yt;

import '../manager/models.dart';

class CuratedClipChannel {
  const CuratedClipChannel({
    required this.name,
    required this.handle,
    required this.channelId,
    required this.formats,
  });

  final String name;
  final String handle;
  final String channelId;
  final List<ContentFormat> formats;

  factory CuratedClipChannel.fromJson(Map<String, dynamic> json) => CuratedClipChannel(
        name: (json['name'] ?? '').toString(),
        handle: (json['handle'] ?? '').toString(),
        channelId: (json['channelId'] ?? '').toString(),
        formats: ((json['formats'] as List<dynamic>?) ?? const [])
            .map((f) => ContentFormatExt.fromString(f.toString()))
            .toList(),
      );
}

class ClipItem {
  const ClipItem({
    required this.videoId,
    required this.rawTitle,
    required this.seriesTitle,
    required this.channelName,
    required this.format,
    required this.thumbnailUrl,
    required this.publishedAt,
  });

  final String videoId;
  final String rawTitle;
  final String seriesTitle;
  final String channelName;
  final ContentFormat format;
  final String thumbnailUrl;
  final DateTime publishedAt;
}

class _CachedStreamEntry {
  const _CachedStreamEntry(this.streamUrl, this.expiresAt);
  final String streamUrl;
  final DateTime expiresAt;
}

/// Zero-Quota Clips [Alpha] Fetcher (Section 7.1 & 7.2):
/// 1. Loads curated official channels from `assets/config/clips_channels.json` and filters by user preferences.
/// 2. Fetches public Atom RSS feeds (zero API key, zero quota) with companion cache fallback.
/// 3. Filters promotional shorts/trailers and rejects videos > 240s.
/// 4. Resolves direct stream URLs on-demand via `youtube_explode_dart` with a 30-minute memory cache.
class ClipsFetcher {
  ClipsFetcher({required this.buildConfig, Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(seconds: 15),
              ),
            );

  final KomicoBuildConfig buildConfig;
  final Dio _dio;
  final Map<String, _CachedStreamEntry> _streamCache = {};

  static const _promoKeywords = [
    'trailer',
    'teaser',
    'pv',
    'official',
    'announcement',
    '#shorts',
    'promo',
    'preview',
  ];

  static final RegExp _noiseSuffixPattern = RegExp(
    r'(\||-|–|—|:)?\s*(official\s*)?(trailer|teaser|pv|promo|preview|announcement|#shorts|webtoon|manga|manhwa|comics?).*$',
    caseSensitive: false,
  );
  static final RegExp _bracketsPattern = RegExp(r'[\(\[\{][^\)\]\}]*[\)\]\}]');

  Future<List<CuratedClipChannel>> loadCuratedChannels() async {
    final raw = await rootBundle.loadString('assets/config/clips_channels.json');
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final list = (decoded['channels'] as List<dynamic>?) ?? const [];
    return list
        .whereType<Map<String, dynamic>>()
        .map(CuratedClipChannel.fromJson)
        .toList();
  }

  /// Extracts a clean, searchable series title from a YouTube trailer/promo title.
  static String extractSeriesTitle(String rawVideoTitle) {
    var cleaned = rawVideoTitle.replaceAll(_bracketsPattern, ' ');
    cleaned = cleaned.replaceAll(_noiseSuffixPattern, ' ');
    cleaned = cleaned.replaceAll(RegExp(r'#\w+'), ' ');
    cleaned = cleaned.replaceAll(RegExp(r'["“”‘’]'), '');
    cleaned = cleaned.replaceAll(RegExp(r'\s+'), ' ').trim();
    return cleaned.isEmpty ? rawVideoTitle.trim() : cleaned;
  }

  static bool matchesPromoFilter(String title) {
    final lower = title.toLowerCase();
    return _promoKeywords.any(lower.contains);
  }

  Future<List<ClipItem>> fetchClipsFeed(Map<ContentFormat, FormatPreference> formatPrefs) async {
    final channels = await loadCuratedChannels();

    // Exclude channels whose formats are all Disliked; prioritize Liked channels first.
    final eligible = channels.where((ch) {
      return ch.formats.any((f) => (formatPrefs[f] ?? FormatPreference.neutral) != FormatPreference.dislike);
    }).toList()
      ..sort((a, b) {
        final aLiked = a.formats.any((f) => formatPrefs[f] == FormatPreference.like) ? 0 : 1;
        final bLiked = b.formats.any((f) => formatPrefs[f] == FormatPreference.like) ? 0 : 1;
        return aLiked.compareTo(bLiked);
      });

    final allClips = <ClipItem>[];
    final futures = eligible.take(8).map((channel) => _fetchChannelAtomRss(channel, formatPrefs));
    final results = await Future.wait(futures);
    for (final chunk in results) {
      allClips.addAll(chunk);
    }

    // Fallback to Komico Companion Backend allowlisted RSS aggregator if direct mobile fetches fail.
    if (allClips.isEmpty) {
      try {
        final activeFormats = ContentFormat.values
            .where((f) => (formatPrefs[f] ?? FormatPreference.neutral) != FormatPreference.dislike)
            .map((f) => f.key)
            .join(',');
        final response = await _dio.get<Map<String, dynamic>>(
          '${buildConfig.serviceBaseUrl}/api/v1/clips/feed',
          queryParameters: {'formats': activeFormats},
        );
        final items = (response.data?['clips'] as List<dynamic>?) ?? const [];
        for (final raw in items.whereType<Map<String, dynamic>>()) {
          allClips.add(
            ClipItem(
              videoId: (raw['videoId'] ?? '').toString(),
              rawTitle: (raw['rawTitle'] ?? '').toString(),
              seriesTitle: (raw['seriesTitle'] ?? '').toString(),
              channelName: (raw['channelName'] ?? '').toString(),
              format: ContentFormatExt.fromString(raw['format'] as String?),
              thumbnailUrl: (raw['thumbnailUrl'] ?? '').toString(),
              publishedAt: DateTime.tryParse((raw['publishedAt'] ?? '').toString()) ?? DateTime.now().toUtc(),
            ),
          );
        }
      } catch (_) {}
    }

    final dedupedById = <String, ClipItem>{};
    for (final clip in allClips) {
      if (clip.videoId.isEmpty) continue;
      dedupedById.putIfAbsent(clip.videoId, () => clip);
    }
    final uniqueClips = dedupedById.values.toList()
      ..sort((a, b) => b.publishedAt.compareTo(a.publishedAt));
    return uniqueClips;
  }

  Future<List<ClipItem>> _fetchChannelAtomRss(
    CuratedClipChannel channel,
    Map<ContentFormat, FormatPreference> formatPrefs,
  ) async {
    try {
      final url = 'https://www.youtube.com/feeds/videos.xml?channel_id=${channel.channelId}';
      final response = await _dio.get<String>(
        url,
        options: Options(responseType: ResponseType.plain),
      );
      final body = response.data;
      if (body == null || body.isEmpty) return const [];

      final doc = XmlDocument.parse(body);
      final entries = doc.findAllElements('entry');
      final preferredFormat = channel.formats.firstWhere(
        (f) => formatPrefs[f] == FormatPreference.like,
        orElse: () => channel.formats.firstWhere(
          (f) => (formatPrefs[f] ?? FormatPreference.neutral) != FormatPreference.dislike,
          orElse: () => channel.formats.firstOrNull ?? ContentFormat.manga,
        ),
      );

      final parsed = <ClipItem>[];
      for (final entry in entries.take(10)) {
        final videoId = entry.findElements('yt:videoId').firstOrNull?.innerText.trim() ?? '';
        final title = entry.findElements('title').firstOrNull?.innerText.trim() ?? '';
        final published = entry.findElements('published').firstOrNull?.innerText.trim() ?? '';
        if (videoId.isEmpty || title.isEmpty) continue;
        if (!matchesPromoFilter(title)) continue;

        parsed.add(
          ClipItem(
            videoId: videoId,
            rawTitle: title,
            seriesTitle: extractSeriesTitle(title),
            channelName: channel.name,
            format: preferredFormat,
            thumbnailUrl: 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
            publishedAt: DateTime.tryParse(published) ?? DateTime.now().toUtc(),
          ),
        );
      }
      return parsed;
    } catch (_) {
      return const [];
    }
  }

  /// Resolves direct playable video stream URL via `youtube_explode_dart`.
  /// Rejects videos longer than 240 seconds and caches resolved URLs in memory for 30 minutes.
  Future<String?> resolvePlayableStreamUrl(String videoId) async {
    final now = DateTime.now().toUtc();
    final cached = _streamCache[videoId];
    if (cached != null && cached.expiresAt.isAfter(now)) {
      return cached.streamUrl;
    }

    final ytClient = yt.YoutubeExplode();
    try {
      final video = await ytClient.videos.get(videoId);
      final duration = video.duration;
      if (duration != null && duration.inSeconds > 240) {
        return null;
      }

      final manifest = await ytClient.videos.streamsClient.getManifest(videoId);
      final muxed = manifest.muxed;
      String? resolvedUrl;
      if (muxed.isNotEmpty) {
        resolvedUrl = muxed.withHighestBitrate().url.toString();
      } else if (manifest.videoOnly.isNotEmpty) {
        resolvedUrl = manifest.videoOnly.withHighestBitrate().url.toString();
      }

      if (resolvedUrl != null) {
        _streamCache[videoId] = _CachedStreamEntry(
          resolvedUrl,
          now.add(const Duration(minutes: 30)),
        );
      }
      return resolvedUrl;
    } catch (_) {
      return null;
    } finally {
      ytClient.close();
    }
  }
}
