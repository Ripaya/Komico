import '../manager/models.dart';

enum ExtensionType { mihon, mangayomiDart, mangayomiJs, local }

class SeriesItem {
  const SeriesItem({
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

  SeriesItem copyWith({
    String? coverUrl,
    String? description,
    ContentFormat? format,
    List<String>? genres,
    List<String>? synonyms,
  }) =>
      SeriesItem(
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

class SeriesDetail {
  const SeriesDetail({
    required this.sourceId,
    required this.seriesUrl,
    required this.title,
    this.coverUrl,
    this.author,
    this.artist,
    this.description,
    this.status = 'Unknown',
    this.format = ContentFormat.manga,
    this.genres = const [],
    this.synonyms = const [],
  });

  final String sourceId;
  final String seriesUrl;
  final String title;
  final String? coverUrl;
  final String? author;
  final String? artist;
  final String? description;
  final String status;
  final ContentFormat format;
  final List<String> genres;
  final List<String> synonyms;

  SeriesDetail copyWith({
    String? coverUrl,
    String? author,
    String? artist,
    String? description,
    String? status,
    ContentFormat? format,
    List<String>? genres,
    List<String>? synonyms,
  }) =>
      SeriesDetail(
        sourceId: sourceId,
        seriesUrl: seriesUrl,
        title: title,
        coverUrl: coverUrl ?? this.coverUrl,
        author: author ?? this.author,
        artist: artist ?? this.artist,
        description: description ?? this.description,
        status: status ?? this.status,
        format: format ?? this.format,
        genres: genres ?? this.genres,
        synonyms: synonyms ?? this.synonyms,
      );
}

class ChapterItem {
  const ChapterItem({
    required this.chapterUrl,
    required this.name,
    required this.chapterNumber,
    this.scanlator,
    this.dateUpload,
  });

  final String chapterUrl;
  final String name;
  final double chapterNumber;
  final String? scanlator;
  final DateTime? dateUpload;
}

class PageImage {
  const PageImage({
    required this.index,
    this.pageUrl = '',
    this.imageUrl,
    this.localFilePath,
    this.headers = const {},
  });

  final int index;
  final String pageUrl;
  final String? imageUrl;
  final String? localFilePath;
  final Map<String, String> headers;

  PageImage withLocalFile(String path) => PageImage(
        index: index,
        pageUrl: pageUrl,
        imageUrl: imageUrl,
        localFilePath: path,
        headers: headers,
      );
}

class CloudflareChallengeSignal implements Exception {
  const CloudflareChallengeSignal({
    required this.targetUrl,
    required this.statusCode,
    this.message = 'Cloudflare verification required',
  });

  final String targetUrl;
  final int statusCode;
  final String message;

  @override
  String toString() => 'CloudflareChallengeSignal($statusCode, $targetUrl): $message';
}

/// Unified Dart Extension Contract (Section 8.2).
/// Implemented by Tier 1 Mihon, Tier 2 Mangayomi (Dart/JS), and Tier 3 Local Archives.
abstract class ExtensionSource {
  String get id;
  String get name;
  String get lang;
  ExtensionType get type;

  Future<List<SeriesItem>> getPopular(int page);
  Future<List<SeriesItem>> getLatest(int page);
  Future<List<SeriesItem>> search(String query, int page, Map<String, dynamic> filters);
  Future<SeriesDetail> getDetails(String seriesUrl);
  Future<List<ChapterItem>> getChapters(String seriesUrl);
  Future<List<PageImage>> getPages(String chapterUrl);
}
