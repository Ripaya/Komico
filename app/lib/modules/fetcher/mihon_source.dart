import 'dart:convert';

import 'package:flutter/services.dart';

import '../manager/models.dart';
import 'extension_source.dart';

class InstalledMihonDescriptor {
  const InstalledMihonDescriptor({
    required this.pkgName,
    required this.name,
    required this.lang,
    required this.versionCode,
    required this.versionName,
    required this.className,
    required this.isNsfw,
  });

  final String pkgName;
  final String name;
  final String lang;
  final int versionCode;
  final String versionName;
  final String className;
  final bool isNsfw;

  factory InstalledMihonDescriptor.fromJson(Map<String, dynamic> json) => InstalledMihonDescriptor(
        pkgName: (json['pkgName'] ?? '').toString(),
        name: (json['name'] ?? 'Extension').toString(),
        lang: (json['lang'] ?? 'all').toString(),
        versionCode: (json['versionCode'] as num?)?.toInt() ?? 1,
        versionName: (json['versionName'] ?? '1.0.0').toString(),
        className: (json['className'] ?? '').toString(),
        isNsfw: json['isNsfw'] as bool? ?? false,
      );
}

/// Flutter MethodChannel client for `ripe.komico/mihon_bridge` (Section 8.3).
class MihonBridgeClient {
  static const MethodChannel _channel = MethodChannel('ripe.komico/mihon_bridge');

  Future<List<InstalledMihonDescriptor>> listInstalledExtensions() async {
    try {
      final rawJson = await _channel.invokeMethod<String>('listInstalledExtensions');
      if (rawJson == null || rawJson.isEmpty) return const [];
      final list = jsonDecode(rawJson) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(InstalledMihonDescriptor.fromJson)
          .toList();
    } on MissingPluginException {
      return const [];
    }
  }

  Future<String> callSource({
    required String pkgName,
    required String className,
    required String method,
    Map<String, dynamic> args = const {},
  }) async {
    try {
      final raw = await _channel.invokeMethod<String>('callSource', {
        'pkgName': pkgName,
        'className': className,
        'method': method,
        'argsJson': jsonEncode(args),
      });
      return raw ?? '{}';
    } on PlatformException catch (e) {
      if (e.code == 'CLOUDFLARE_CHALLENGE') {
        final details = (e.details as Map?) ?? {};
        throw CloudflareChallengeSignal(
          targetUrl: (details['targetUrl'] ?? '').toString(),
          statusCode: (details['statusCode'] as num?)?.toInt() ?? 403,
          message: e.message ?? 'Cloudflare challenge triggered',
        );
      }
      rethrow;
    }
  }

  Future<int> syncCookies(String url, List<Map<String, dynamic>> cookies) async {
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>('syncCookies', {
        'url': url,
        'cookies': cookies,
      });
      return (res?['synced'] as num?)?.toInt() ?? 0;
    } on MissingPluginException {
      return 0;
    }
  }

  Future<void> clearCookies() async {
    try {
      await _channel.invokeMethod<bool>('clearCookies');
    } on MissingPluginException {
      // Ignored on non-Android hosts.
    }
  }

  Future<void> installExtensionApk(String apkPath) async {
    await _channel.invokeMethod<bool>('installExtensionApk', {'apkPath': apkPath});
  }

  Future<Map<String, dynamic>> getBridgeDiagnostics() async {
    try {
      final raw = await _channel.invokeMethod<String>('getBridgeDiagnostics');
      if (raw == null || raw.isEmpty) return const {};
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } on MissingPluginException {
      return const {'status': 'unavailable_on_host'};
    }
  }
}

/// Tier 1 ExtensionSource backed by an installed Mihon APK via Kotlin PathClassLoader bridge.
class MihonExtensionSource implements ExtensionSource {
  MihonExtensionSource({
    required this.descriptor,
    required this.bridge,
  });

  final InstalledMihonDescriptor descriptor;
  final MihonBridgeClient bridge;

  @override
  String get id => 'mihon:${descriptor.pkgName}:${descriptor.className}';

  @override
  String get name => descriptor.name;

  @override
  String get lang => descriptor.lang;

  @override
  ExtensionType get type => ExtensionType.mihon;

  @override
  Future<List<SeriesItem>> getPopular(int page) async {
    final raw = await bridge.callSource(
      pkgName: descriptor.pkgName,
      className: descriptor.className,
      method: 'getPopular',
      args: {'page': page},
    );
    return _parseMangasPage(raw);
  }

  @override
  Future<List<SeriesItem>> getLatest(int page) async {
    final raw = await bridge.callSource(
      pkgName: descriptor.pkgName,
      className: descriptor.className,
      method: 'getLatest',
      args: {'page': page},
    );
    return _parseMangasPage(raw);
  }

  @override
  Future<List<SeriesItem>> search(String query, int page, Map<String, dynamic> filters) async {
    final raw = await bridge.callSource(
      pkgName: descriptor.pkgName,
      className: descriptor.className,
      method: 'search',
      args: {'query': query, 'page': page, 'filters': filters},
    );
    return _parseMangasPage(raw);
  }

  @override
  Future<SeriesDetail> getDetails(String seriesUrl) async {
    final raw = await bridge.callSource(
      pkgName: descriptor.pkgName,
      className: descriptor.className,
      method: 'getDetails',
      args: {'seriesUrl': seriesUrl},
    );
    final map = jsonDecode(raw) as Map<String, dynamic>;
    final genres = (map['genre']?.toString() ?? '')
        .split(',')
        .map((g) => g.trim())
        .where((g) => g.isNotEmpty)
        .toList();
    return SeriesDetail(
      sourceId: id,
      seriesUrl: (map['url']?.toString().isNotEmpty == true) ? map['url'].toString() : seriesUrl,
      title: (map['title'] ?? '').toString(),
      coverUrl: map['thumbnailUrl'] as String?,
      author: map['author'] as String?,
      artist: map['artist'] as String?,
      description: map['description'] as String?,
      status: _statusName((map['status'] as num?)?.toInt() ?? 0),
      format: _inferFormat(genres, map['title']?.toString() ?? ''),
      genres: genres,
    );
  }

  @override
  Future<List<ChapterItem>> getChapters(String seriesUrl) async {
    final raw = await bridge.callSource(
      pkgName: descriptor.pkgName,
      className: descriptor.className,
      method: 'getChapters',
      args: {'seriesUrl': seriesUrl},
    );
    final list = jsonDecode(raw) as List<dynamic>;
    return list.whereType<Map<String, dynamic>>().map((m) {
      final ms = (m['dateUpload'] as num?)?.toInt() ?? 0;
      return ChapterItem(
        chapterUrl: (m['url'] ?? '').toString(),
        name: (m['name'] ?? 'Chapter').toString(),
        chapterNumber: (m['chapterNumber'] as num?)?.toDouble() ?? 0.0,
        scanlator: m['scanlator'] as String?,
        dateUpload: ms > 0 ? DateTime.fromMillisecondsSinceEpoch(ms) : null,
      );
    }).toList();
  }

  @override
  Future<List<PageImage>> getPages(String chapterUrl) async {
    final raw = await bridge.callSource(
      pkgName: descriptor.pkgName,
      className: descriptor.className,
      method: 'getPages',
      args: {'chapterUrl': chapterUrl},
    );
    final list = jsonDecode(raw) as List<dynamic>;
    return list.whereType<Map<String, dynamic>>().map((m) {
      final rawHeaders = m['headers'];
      final headers = rawHeaders is Map
          ? rawHeaders.map((k, v) => MapEntry(k.toString(), v.toString()))
          : const <String, String>{};
      return PageImage(
        index: (m['index'] as num?)?.toInt() ?? 0,
        pageUrl: (m['url'] ?? '').toString(),
        imageUrl: m['imageUrl'] as String?,
        headers: headers,
      );
    }).toList();
  }

  List<SeriesItem> _parseMangasPage(String raw) {
    final map = jsonDecode(raw) as Map<String, dynamic>;
    final mangas = (map['mangas'] as List<dynamic>?) ?? const [];
    return mangas.whereType<Map<String, dynamic>>().map((m) {
      final genres = (m['genre']?.toString() ?? '')
          .split(',')
          .map((g) => g.trim())
          .where((g) => g.isNotEmpty)
          .toList();
      final title = (m['title'] ?? '').toString();
      return SeriesItem(
        sourceId: id,
        sourceName: name,
        seriesUrl: (m['url'] ?? '').toString(),
        title: title,
        coverUrl: m['thumbnailUrl'] as String?,
        description: m['description'] as String?,
        format: _inferFormat(genres, title),
        genres: genres,
      );
    }).toList();
  }

  static ContentFormat _inferFormat(List<String> genres, String title) {
    final joined = '${genres.join(' ')} $title'.toLowerCase();
    return ContentFormatExt.fromString(joined);
  }

  static String _statusName(int code) => switch (code) {
        1 => 'Ongoing',
        2 => 'Completed',
        3 => 'Licensed',
        4 => 'Finished',
        5 => 'Cancelled',
        6 => 'On Hiatus',
        _ => 'Unknown',
      };
}
