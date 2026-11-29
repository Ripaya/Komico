import 'dart:convert';
import 'package:xml/xml.dart';
import '../database/models.dart';

/// Universal third-party importers (Section 8.2):
/// - MyAnimeList `.xml` export
/// - Kenmei `.csv` export
/// - League of Comic Geeks `.csv` export
/// - Kotatsu `.json` backup
abstract final class ExternalLibraryImporters {
  static List<WorkRecord> importMalXml(String xmlContent) {
    final doc = XmlDocument.parse(xmlContent);
    final now = DateTime.now().millisecondsSinceEpoch;
    final works = <WorkRecord>[];

    for (final manga in doc.findAllElements('manga')) {
      String text(String tag) {
        final el = manga.findElements(tag);
        return el.isEmpty ? '' : el.first.innerText.trim();
      }

      final id = text('manga_mangadb_id');
      final title = text('manga_title');
      if (title.isEmpty) continue;
      final score = double.tryParse(text('my_score'));
      final status = text('my_status');

      works.add(
        WorkRecord(
          workKey: id.isNotEmpty ? 'mal:$id' : 'mal_${title.toLowerCase().hashCode}',
          title: title,
          medium: WorkMedium.manga,
          status: status.isNotEmpty ? status : 'Reading',
          trackerStatus: status.isNotEmpty ? status : 'Reading',
          personalScore: score != null && score > 0 ? score : null,
          sourceId: 'mal_import',
          inShelf: true,
          addedAt: now,
          updatedAt: now,
        ),
      );
    }
    return works;
  }

  static List<WorkRecord> importKenmeiCsv(String csvContent) {
    final rows = _parseCsv(csvContent);
    if (rows.length < 2) return const [];
    final header = rows.first.map((h) => h.toLowerCase().trim()).toList();
    final titleIdx = header.indexWhere((h) => h.contains('title') || h.contains('series'));
    final statusIdx = header.indexWhere((h) => h.contains('status'));
    final scoreIdx = header.indexWhere((h) => h.contains('score') || h.contains('rating'));
    if (titleIdx < 0) return const [];

    final now = DateTime.now().millisecondsSinceEpoch;
    final results = <WorkRecord>[];
    for (int i = 1; i < rows.length; i++) {
      final row = rows[i];
      if (titleIdx >= row.length) continue;
      final title = row[titleIdx].trim();
      if (title.isEmpty) continue;
      final status = statusIdx >= 0 && statusIdx < row.length ? row[statusIdx].trim() : 'Reading';
      final score = scoreIdx >= 0 && scoreIdx < row.length ? double.tryParse(row[scoreIdx].trim()) : null;

      results.add(
        WorkRecord(
          workKey: 'kenmei:${title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}',
          title: title,
          medium: WorkMedium.manhwa,
          trackerStatus: status.isEmpty ? 'Reading' : status,
          personalScore: score,
          sourceId: 'kenmei_csv',
          inShelf: true,
          addedAt: now,
          updatedAt: now,
        ),
      );
    }
    return results;
  }

  static List<WorkRecord> importLeagueOfComicGeeksCsv(String csvContent) {
    final rows = _parseCsv(csvContent);
    if (rows.length < 2) return const [];
    final header = rows.first.map((h) => h.toLowerCase().trim()).toList();
    final titleIdx = header.indexWhere((h) => h.contains('series') || h.contains('title'));
    final publisherIdx = header.indexWhere((h) => h.contains('publisher'));
    if (titleIdx < 0) return const [];

    final now = DateTime.now().millisecondsSinceEpoch;
    final seen = <String>{};
    final results = <WorkRecord>[];
    for (int i = 1; i < rows.length; i++) {
      final row = rows[i];
      if (titleIdx >= row.length) continue;
      final title = row[titleIdx].trim();
      if (title.isEmpty || !seen.add(title.toLowerCase())) continue;
      final pub = publisherIdx >= 0 && publisherIdx < row.length ? row[publisherIdx].trim() : '';

      results.add(
        WorkRecord(
          workKey: 'locg:${title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}',
          title: title,
          medium: WorkMedium.westernComic,
          author: pub,
          trackerStatus: 'Reading',
          sourceId: 'locg_csv',
          inShelf: true,
          addedAt: now,
          updatedAt: now,
        ),
      );
    }
    return results;
  }

  static List<WorkRecord> importKotatsuJson(String jsonContent) {
    final decoded = jsonDecode(jsonContent);
    final items = decoded is List ? decoded : (decoded is Map ? (decoded['favourites'] as List? ?? const []) : const []);
    final now = DateTime.now().millisecondsSinceEpoch;
    final works = <WorkRecord>[];
    for (final raw in items) {
      if (raw is! Map) continue;
      final manga = (raw['manga'] as Map?) ?? raw;
      final title = (manga['title'] ?? '').toString().trim();
      if (title.isEmpty) continue;
      works.add(
        WorkRecord(
          workKey: 'kotatsu:${manga['id'] ?? title.toLowerCase().hashCode}',
          title: title,
          coverUrl: (manga['cover_url'] ?? '').toString(),
          author: (manga['author'] ?? '').toString(),
          sourceId: (manga['source'] ?? 'kotatsu_import').toString(),
          sourceUrl: (manga['public_url'] ?? manga['url'] ?? '').toString(),
          inShelf: true,
          addedAt: now,
          updatedAt: now,
        ),
      );
    }
    return works;
  }

  static List<List<String>> _parseCsv(String input) {
    final lines = const LineSplitter().convert(input);
    return lines.where((l) => l.trim().isNotEmpty).map((line) {
      final fields = <String>[];
      final buf = StringBuffer();
      var inQuotes = false;
      for (int i = 0; i < line.length; i++) {
        final ch = line[i];
        if (ch == '"') {
          inQuotes = !inQuotes;
        } else if (ch == ',' && !inQuotes) {
          fields.add(buf.toString());
          buf.clear();
        } else {
          buf.write(ch);
        }
      }
      fields.add(buf.toString());
      return fields;
    }).toList();
  }
}
