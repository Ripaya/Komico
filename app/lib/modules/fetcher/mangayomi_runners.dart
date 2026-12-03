import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:dart_eval/dart_eval.dart';
import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:xml/xml.dart';

import '../manager/models.dart';
import 'extension_source.dart';

Map<String, dynamic>? _asStringMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((k, v) => MapEntry(k.toString(), v));
  }
  return null;
}

final RegExp _naturalTokenRe = RegExp(r'(\d+|\D+)');

/// Natural sort comparator so `page2.jpg` sorts before `page10.jpg`.
int naturalCompareStrings(String a, String b) {
  final aMatches = _naturalTokenRe.allMatches(a.toLowerCase()).map((m) => m.group(0)!).toList();
  final bMatches = _naturalTokenRe.allMatches(b.toLowerCase()).map((m) => m.group(0)!).toList();
  final len = aMatches.length < bMatches.length ? aMatches.length : bMatches.length;

  for (var i = 0; i < len; i++) {
    final ta = aMatches[i];
    final tb = bMatches[i];
    if (ta == tb) continue;
    final na = int.tryParse(ta);
    final nb = int.tryParse(tb);
    if (na != null && nb != null) {
      final cmp = na.compareTo(nb);
      if (cmp != 0) return cmp;
    } else {
      final cmp = ta.compareTo(tb);
      if (cmp != 0) return cmp;
    }
  }
  return aMatches.length.compareTo(bMatches.length);
}

/// Tier 2 (Dart): Executes Mangayomi Dart extension scripts inside a background Isolate
/// using `dart_eval` (Section 8.4).
class MangayomiDartSource implements ExtensionSource {
  MangayomiDartSource({required this.script});

  final InstalledScriptExtension script;

  @override
  String get id => 'mangayomi_dart:${script.id}';

  @override
  String get name => script.name;

  @override
  String get lang => script.lang;

  @override
  ExtensionType get type => ExtensionType.mangayomiDart;

  Future<dynamic> _invokeInIsolate(String functionName, List<dynamic> args) async {
    final sourceCode = script.sourceCode;
    final serializedArgs = jsonEncode(args);

    final rawResult = await Isolate.run<String>(() {
      final compiler = Compiler();
      final program = compiler.compile({
        'komico_ext': {'main.dart': sourceCode},
      });
      final runtime = Runtime.ofProgram(program);
      final output = runtime.executeLib(
        'package:komico_ext/main.dart',
        functionName,
        [serializedArgs],
      );
      return output?.toString() ?? '[]';
    });

    return jsonDecode(rawResult);
  }

  @override
  Future<List<SeriesItem>> getPopular(int page) async {
    final decoded = await _invokeInIsolate('getPopular', [page]);
    return _mapSeriesList(decoded);
  }

  @override
  Future<List<SeriesItem>> getLatest(int page) async {
    final decoded = await _invokeInIsolate('getLatest', [page]);
    return _mapSeriesList(decoded);
  }

  @override
  Future<List<SeriesItem>> search(String query, int page, Map<String, dynamic> filters) async {
    final decoded = await _invokeInIsolate('search', [query, page, filters]);
    return _mapSeriesList(decoded);
  }

  @override
  Future<SeriesDetail> getDetails(String seriesUrl) async {
    final decoded = await _invokeInIsolate('getDetails', [seriesUrl]);
    final map = _asStringMap(decoded) ?? <String, dynamic>{};
    return SeriesDetail(
      sourceId: id,
      seriesUrl: seriesUrl,
      title: (map['title'] ?? name).toString(),
      coverUrl: map['coverUrl']?.toString(),
      author: map['author']?.toString(),
      artist: map['artist']?.toString(),
      description: map['description']?.toString(),
      status: (map['status'] ?? 'Unknown').toString(),
      format: ContentFormatExt.fromString(map['format']?.toString()),
      genres: ((map['genres'] as List<dynamic>?) ?? const []).map((e) => e.toString()).toList(),
    );
  }

  @override
  Future<List<ChapterItem>> getChapters(String seriesUrl) async {
    final decoded = await _invokeInIsolate('getChapters', [seriesUrl]);
    final list = decoded is List ? decoded : const [];
    return list.map(_asStringMap).whereType<Map<String, dynamic>>().map((m) {
      return ChapterItem(
        chapterUrl: (m['url'] ?? '').toString(),
        name: (m['name'] ?? 'Chapter').toString(),
        chapterNumber: (m['chapterNumber'] as num?)?.toDouble() ?? 1.0,
        scanlator: m['scanlator']?.toString(),
      );
    }).toList();
  }

  @override
  Future<List<PageImage>> getPages(String chapterUrl) async {
    final decoded = await _invokeInIsolate('getPages', [chapterUrl]);
    final list = decoded is List ? decoded : const [];
    final pages = <PageImage>[];
    for (var i = 0; i < list.length; i++) {
      final entry = list[i];
      if (entry is String) {
        pages.add(PageImage(index: i, imageUrl: entry));
        continue;
      }
      final map = _asStringMap(entry);
      if (map == null) continue;
      pages.add(
        PageImage(
          index: (map['index'] as num?)?.toInt() ?? i,
          imageUrl: (map['imageUrl'] ?? map['url'])?.toString(),
        ),
      );
    }
    return pages;
  }

  List<SeriesItem> _mapSeriesList(dynamic decoded) {
    final list = decoded is List ? decoded : const [];
    return list.map(_asStringMap).whereType<Map<String, dynamic>>().map((m) {
      return SeriesItem(
        sourceId: id,
        sourceName: name,
        seriesUrl: (m['url'] ?? '').toString(),
        title: (m['title'] ?? '').toString(),
        coverUrl: (m['coverUrl'] ?? m['imageUrl'])?.toString(),
        description: m['description']?.toString(),
        format: ContentFormatExt.fromString(m['format']?.toString()),
        genres: ((m['genres'] as List<dynamic>?) ?? const []).map((e) => e.toString()).toList(),
      );
    }).toList();
  }
}

/// Tier 2 (JavaScript): Executes Mangayomi JS extension scripts inside a background Isolate
/// using `flutter_qjs` (`IsolateQjs`) (Section 8.4).
class MangayomiJsSource implements ExtensionSource {
  MangayomiJsSource({required this.script});

  final InstalledScriptExtension script;

  @override
  String get id => 'mangayomi_js:${script.id}';

  @override
  String get name => script.name;

  @override
  String get lang => script.lang;

  @override
  ExtensionType get type => ExtensionType.mangayomiJs;

  Future<dynamic> _evaluateJs(String method, List<dynamic> args) async {
    final engine = IsolateQjs();
    try {
      final encodedArgs = jsonEncode(args);
      final wrapped = '''
        (async function() {
          ${script.sourceCode}
          const fn = (typeof $method === 'function')
            ? $method
            : (typeof extension !== 'undefined' && typeof extension.$method === 'function' ? extension.$method.bind(extension) : null);
          if (!fn) return '[]';
          const out = await fn(...$encodedArgs);
          return typeof out === 'string' ? out : JSON.stringify(out ?? []);
        })();
      ''';
      final result = await engine.evaluate(wrapped);
      if (result is String && result.trim().isNotEmpty) {
        return jsonDecode(result);
      }
      return result;
    } finally {
      await engine.close();
    }
  }

  @override
  Future<List<SeriesItem>> getPopular(int page) async {
    final decoded = await _evaluateJs('getPopular', [page]);
    return _mapSeries(decoded);
  }

  @override
  Future<List<SeriesItem>> getLatest(int page) async {
    final decoded = await _evaluateJs('getLatest', [page]);
    return _mapSeries(decoded);
  }

  @override
  Future<List<SeriesItem>> search(String query, int page, Map<String, dynamic> filters) async {
    final decoded = await _evaluateJs('search', [query, page, filters]);
    return _mapSeries(decoded);
  }

  @override
  Future<SeriesDetail> getDetails(String seriesUrl) async {
    final decoded = await _evaluateJs('getDetails', [seriesUrl]);
    final map = _asStringMap(decoded) ?? <String, dynamic>{};
    return SeriesDetail(
      sourceId: id,
      seriesUrl: seriesUrl,
      title: (map['title'] ?? name).toString(),
      coverUrl: map['coverUrl']?.toString(),
      author: map['author']?.toString(),
      artist: map['artist']?.toString(),
      description: map['description']?.toString(),
      status: (map['status'] ?? 'Unknown').toString(),
      format: ContentFormatExt.fromString(map['format']?.toString()),
      genres: ((map['genres'] as List<dynamic>?) ?? const []).map((e) => e.toString()).toList(),
    );
  }

  @override
  Future<List<ChapterItem>> getChapters(String seriesUrl) async {
    final decoded = await _evaluateJs('getChapters', [seriesUrl]);
    final list = decoded is List ? decoded : const [];
    return list.map(_asStringMap).whereType<Map<String, dynamic>>().map((m) {
      return ChapterItem(
        chapterUrl: (m['url'] ?? '').toString(),
        name: (m['name'] ?? 'Chapter').toString(),
        chapterNumber: (m['chapterNumber'] as num?)?.toDouble() ?? 1.0,
        scanlator: m['scanlator']?.toString(),
      );
    }).toList();
  }

  @override
  Future<List<PageImage>> getPages(String chapterUrl) async {
    final decoded = await _evaluateJs('getPages', [chapterUrl]);
    final list = decoded is List ? decoded : const [];
    final pages = <PageImage>[];
    for (var i = 0; i < list.length; i++) {
      final entry = list[i];
      if (entry is String) {
        pages.add(PageImage(index: i, imageUrl: entry));
        continue;
      }
      final map = _asStringMap(entry);
      if (map == null) continue;
      pages.add(
        PageImage(
          index: (map['index'] as num?)?.toInt() ?? i,
          imageUrl: (map['imageUrl'] ?? map['url'])?.toString(),
        ),
      );
    }
    return pages;
  }

  List<SeriesItem> _mapSeries(dynamic decoded) {
    final list = decoded is List ? decoded : const [];
    return list.map(_asStringMap).whereType<Map<String, dynamic>>().map((m) {
      return SeriesItem(
        sourceId: id,
        sourceName: name,
        seriesUrl: (m['url'] ?? '').toString(),
        title: (m['title'] ?? '').toString(),
        coverUrl: (m['coverUrl'] ?? m['imageUrl'])?.toString(),
        description: m['description']?.toString(),
        format: ContentFormatExt.fromString(m['format']?.toString()),
        genres: ((m['genres'] as List<dynamic>?) ?? const []).map((e) => e.toString()).toList(),
      );
    }).toList();
  }
}

/// Tier 3: Local Archive Source (`.cbz`, `.cbr`, `.epub`) reading from the user's
/// Komico local vault folder (Section 8.1).
class LocalArchiveSource implements ExtensionSource {
  @override
  String get id => 'local:archives';

  @override
  String get name => 'Local Archives';

  @override
  String get lang => 'all';

  @override
  ExtensionType get type => ExtensionType.local;

  static const _supportedExts = {'.cbz', '.cbr', '.epub', '.zip'};
  static const _imageExts = {'.jpg', '.jpeg', '.png', '.webp', '.gif', '.avif'};

  Future<Directory> _localRoot() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'komico_local_archives'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<List<SeriesItem>> _scanSeries({String? query}) async {
    final root = await _localRoot();
    final items = <SeriesItem>[];
    final lowerQuery = query?.trim().toLowerCase() ?? '';

    await for (final entity in root.list(followLinks: false)) {
      final baseName = p.basenameWithoutExtension(entity.path);
      if (lowerQuery.isNotEmpty && !baseName.toLowerCase().contains(lowerQuery)) continue;

      if (entity is Directory) {
        items.add(
          SeriesItem(
            sourceId: id,
            sourceName: name,
            seriesUrl: entity.path,
            title: baseName,
            format: ContentFormat.comic,
          ),
        );
      } else if (entity is File && _supportedExts.contains(p.extension(entity.path).toLowerCase())) {
        items.add(
          SeriesItem(
            sourceId: id,
            sourceName: name,
            seriesUrl: entity.path,
            title: baseName,
            format: ContentFormat.comic,
          ),
        );
      }
    }
    items.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return items;
  }

  @override
  Future<List<SeriesItem>> getPopular(int page) => page == 1 ? _scanSeries() : Future.value(const []);

  @override
  Future<List<SeriesItem>> getLatest(int page) => page == 1 ? _scanSeries() : Future.value(const []);

  @override
  Future<List<SeriesItem>> search(String query, int page, Map<String, dynamic> filters) =>
      page == 1 ? _scanSeries(query: query) : Future.value(const []);

  @override
  Future<SeriesDetail> getDetails(String seriesUrl) async {
    final title = p.basenameWithoutExtension(seriesUrl);
    String? author;
    String? description;

    // Parse ComicInfo.xml inside CBZ/ZIP archives when present.
    final file = File(seriesUrl);
    if (await file.exists()) {
      try {
        final bytes = await file.readAsBytes();
        final archive = ZipDecoder().decodeBytes(bytes);
        final comicInfo = archive.files.where((f) => f.name.toLowerCase().endsWith('comicinfo.xml'));
        if (comicInfo.isNotEmpty) {
          final doc = XmlDocument.parse(utf8.decode(comicInfo.first.content as List<int>));
          author = doc.findAllElements('Writer').firstOrNull?.innerText;
          description = doc.findAllElements('Summary').firstOrNull?.innerText;
        }
      } catch (_) {}
    }

    return SeriesDetail(
      sourceId: id,
      seriesUrl: seriesUrl,
      title: title,
      author: author,
      description: description ?? 'Local archive stored on this device.',
      status: 'Local',
      format: ContentFormat.comic,
    );
  }

  @override
  Future<List<ChapterItem>> getChapters(String seriesUrl) async {
    final dir = Directory(seriesUrl);
    if (await dir.exists()) {
      final files = await dir
          .list()
          .where((e) => e is File && _supportedExts.contains(p.extension(e.path).toLowerCase()))
          .cast<File>()
          .toList();
      files.sort((a, b) => naturalCompareStrings(p.basename(a.path), p.basename(b.path)));
      return List.generate(
        files.length,
        (i) => ChapterItem(
          chapterUrl: files[i].path,
          name: p.basenameWithoutExtension(files[i].path),
          chapterNumber: (i + 1).toDouble(),
        ),
      );
    }

    return [
      ChapterItem(
        chapterUrl: seriesUrl,
        name: p.basenameWithoutExtension(seriesUrl),
        chapterNumber: 1.0,
      ),
    ];
  }

  @override
  Future<List<PageImage>> getPages(String chapterUrl) async {
    final file = File(chapterUrl);
    if (!await file.exists()) return const [];

    final bytes = await file.readAsBytes();
    if (bytes.length >= 4 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x61 &&
        bytes[2] == 0x72 &&
        bytes[3] == 0x21) {
      throw UnsupportedError(
        'RAR-compressed .cbr archives are not supported directly. Please convert to .cbz (ZIP).',
      );
    }

    final tempDir = await getTemporaryDirectory();
    final chapterHash = sha1.convert(utf8.encode(chapterUrl)).toString().substring(0, 16);
    final extractDir = Directory(p.join(tempDir.path, 'komico_pages', 'local_$chapterHash'));
    if (!await extractDir.exists()) {
      await extractDir.create(recursive: true);
    }

    final archive = ZipDecoder().decodeBytes(bytes);
    final imageFiles = archive.files
        .where((f) => f.isFile && _imageExts.contains(p.extension(f.name).toLowerCase()))
        .toList()
      ..sort((a, b) => naturalCompareStrings(a.name, b.name));

    final pages = <PageImage>[];
    for (var i = 0; i < imageFiles.length; i++) {
      final entry = imageFiles[i];
      final outPath = p.join(extractDir.path, '${i.toString().padLeft(4, '0')}${p.extension(entry.name)}');
      final outFile = File(outPath);
      if (!await outFile.exists()) {
        await outFile.writeAsBytes(entry.content as List<int>, flush: true);
      }
      pages.add(PageImage(index: i, localFilePath: outPath));
    }
    return pages;
  }
}
