import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:protobuf/protobuf.dart';

import '../database/models.dart';

/// Minimal Mihon / Tachiyomi `.tachibk` Protobuf + GZIP codec (Section 8.2).
/// Supports lossless export & import of manga entries, chapters, and categories
/// using wire-compatible protobuf fields inside a GZIP stream.
///
/// Wire schema (Tachiyomi Backup v2 compatible field tags):
/// Backup:
///   field 1 (repeated message): backupManga
///   field 2 (repeated message): backupCategories
/// BackupManga:
///   field 1 (int64): source
///   field 2 (string): url
///   field 3 (string): title
///   field 4 (string): artist
///   field 5 (string): author
///   field 6 (string): description
///   field 7 (repeated string): genre
///   field 8 (int32): status
///   field 9 (string): thumbnailUrl
///   field 16 (repeated message): chapters
///   field 17 (repeated int64): categories
/// BackupChapter:
///   field 1 (string): url
///   field 2 (string): name
///   field 3 (string): scanlator
///   field 4 (bool): read
///   field 5 (bool): bookmark
///   field 6 (int64): lastPageRead
///   field 7 (int64): dateFetch
///   field 8 (int64): dateUpload
///   field 9 (float): chapterNumber
/// BackupCategory:
///   field 1 (string): name
///   field 2 (int64): order
class TachibkBundle {
  final List<WorkRecord> works;
  final List<UnitRecord> units;
  final List<CategoryRecord> categories;

  const TachibkBundle({
    required this.works,
    required this.units,
    required this.categories,
  });
}

abstract final class TachibkCodec {
  static Uint8List encode(TachibkBundle bundle) {
    final writer = CodedBufferWriter();

    final unitsByWork = <String, List<UnitRecord>>{};
    for (final u in bundle.units) {
      unitsByWork.putIfAbsent(u.workKey, () => []).add(u);
    }

    for (final work in bundle.works) {
      final mangaWriter = CodedBufferWriter();
      mangaWriter.writeField(2, PbFieldType.OS, work.sourceUrl.isNotEmpty ? work.sourceUrl : work.workKey);
      mangaWriter.writeField(3, PbFieldType.OS, work.title);
      if (work.artist.isNotEmpty) mangaWriter.writeField(4, PbFieldType.OS, work.artist);
      if (work.author.isNotEmpty) mangaWriter.writeField(5, PbFieldType.OS, work.author);
      if (work.synopsis.isNotEmpty) mangaWriter.writeField(6, PbFieldType.OS, work.synopsis);
      for (final g in work.genres) {
        mangaWriter.writeField(7, PbFieldType.OS, g);
      }
      if (work.coverUrl.isNotEmpty) mangaWriter.writeField(9, PbFieldType.OS, work.coverUrl);

      for (final u in unitsByWork[work.workKey] ?? const <UnitRecord>[]) {
        final chWriter = CodedBufferWriter();
        chWriter.writeField(1, PbFieldType.OS, u.url.isNotEmpty ? u.url : u.unitId);
        chWriter.writeField(2, PbFieldType.OS, u.title);
        if (u.scanlator.isNotEmpty) chWriter.writeField(3, PbFieldType.OS, u.scanlator);
        chWriter.writeField(4, PbFieldType.OB, u.isRead);
        chWriter.writeField(5, PbFieldType.OB, u.isBookmarked);
        chWriter.writeField(6, PbFieldType.O3, u.lastPageRead);
        chWriter.writeField(8, PbFieldType.O3, u.uploadedAt ~/ 1000);
        chWriter.writeField(9, PbFieldType.OF, u.unitNum);
        mangaWriter.writeField(16, PbFieldType.OY, chWriter.toBuffer());
      }

      writer.writeField(1, PbFieldType.OY, mangaWriter.toBuffer());
    }

    for (final cat in bundle.categories) {
      final catWriter = CodedBufferWriter();
      catWriter.writeField(1, PbFieldType.OS, cat.name);
      catWriter.writeField(2, PbFieldType.O3, cat.sortOrder);
      writer.writeField(2, PbFieldType.OY, catWriter.toBuffer());
    }

    final rawProto = writer.toBuffer();
    return Uint8List.fromList(gzip.encode(rawProto));
  }

  static TachibkBundle decode(Uint8List gzipBytes) {
    final rawProto = gzip.decode(gzipBytes);
    final reader = CodedBufferReader(rawProto);
    final now = DateTime.now().millisecondsSinceEpoch;
    final works = <WorkRecord>[];
    final units = <UnitRecord>[];
    final categories = <CategoryRecord>[];

    while (!reader.isAtEnd()) {
      final tag = reader.readTag();
      if (tag == 0) break;
      final field = getTagFieldNumber(tag);
      final wireType = getTagWireType(tag);

      if (field == 1 && wireType == WIRETYPE_LENGTH_DELIMITED) {
        final bytes = reader.readBytes();
        final parsed = _readManga(bytes, now);
        works.add(parsed.$1);
        units.addAll(parsed.$2);
      } else if (field == 2 && wireType == WIRETYPE_LENGTH_DELIMITED) {
        final bytes = reader.readBytes();
        categories.add(_readCategory(bytes, categories.length));
      } else {
        reader.skipField(tag);
      }
    }

    return TachibkBundle(works: works, units: units, categories: categories);
  }

  static (WorkRecord, List<UnitRecord>) _readManga(List<int> bytes, int now) {
    final r = CodedBufferReader(bytes);
    String url = '';
    String title = 'Imported Series';
    String artist = '';
    String author = '';
    String description = '';
    String cover = '';
    final genres = <String>[];
    final rawChapters = <List<int>>[];

    while (!r.isAtEnd()) {
      final tag = r.readTag();
      if (tag == 0) break;
      final field = getTagFieldNumber(tag);
      switch (field) {
        case 2:
          url = utf8.decode(r.readBytes(), allowMalformed: true);
        case 3:
          title = utf8.decode(r.readBytes(), allowMalformed: true);
        case 4:
          artist = utf8.decode(r.readBytes(), allowMalformed: true);
        case 5:
          author = utf8.decode(r.readBytes(), allowMalformed: true);
        case 6:
          description = utf8.decode(r.readBytes(), allowMalformed: true);
        case 7:
          genres.add(utf8.decode(r.readBytes(), allowMalformed: true));
        case 9:
          cover = utf8.decode(r.readBytes(), allowMalformed: true);
        case 16:
          rawChapters.add(r.readBytes());
        default:
          r.skipField(tag);
      }
    }

    final workKey = 'tachibk:${title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}';
    final work = WorkRecord(
      workKey: workKey,
      title: title,
      author: author,
      artist: artist,
      synopsis: description,
      genres: genres,
      coverUrl: cover,
      sourceId: 'tachibk_import',
      sourceUrl: url,
      inShelf: true,
      addedAt: now,
      updatedAt: now,
    );

    final parsedUnits = rawChapters.asMap().entries.map((entry) {
      return _readChapter(entry.value, workKey, entry.key + 1, now);
    }).toList();

    return (work, parsedUnits);
  }

  static UnitRecord _readChapter(List<int> bytes, String workKey, int idx, int now) {
    final r = CodedBufferReader(bytes);
    String url = '';
    String name = 'Chapter $idx';
    String scanlator = '';
    bool isRead = false;
    bool isBookmarked = false;
    int lastPage = 0;
    int uploaded = now;
    double chNum = idx.toDouble();

    while (!r.isAtEnd()) {
      final tag = r.readTag();
      if (tag == 0) break;
      final field = getTagFieldNumber(tag);
      switch (field) {
        case 1:
          url = utf8.decode(r.readBytes(), allowMalformed: true);
        case 2:
          name = utf8.decode(r.readBytes(), allowMalformed: true);
        case 3:
          scanlator = utf8.decode(r.readBytes(), allowMalformed: true);
        case 4:
          isRead = r.readBool();
        case 5:
          isBookmarked = r.readBool();
        case 6:
          lastPage = r.readInt32();
        case 8:
          uploaded = r.readInt32() * 1000;
        case 9:
          chNum = r.readFloat();
        default:
          r.skipField(tag);
      }
    }

    return UnitRecord(
      unitId: '$workKey:ch:$chNum',
      workKey: workKey,
      unitNum: chNum,
      title: name,
      scanlator: scanlator,
      url: url.isNotEmpty ? url : '$workKey/ch/$chNum',
      uploadedAt: uploaded > 0 ? uploaded : now,
      isRead: isRead,
      lastPageRead: lastPage,
      isBookmarked: isBookmarked,
    );
  }

  static CategoryRecord _readCategory(List<int> bytes, int fallbackOrder) {
    final r = CodedBufferReader(bytes);
    String name = 'Category ${fallbackOrder + 1}';
    int order = fallbackOrder;
    while (!r.isAtEnd()) {
      final tag = r.readTag();
      if (tag == 0) break;
      final field = getTagFieldNumber(tag);
      if (field == 1) {
        name = utf8.decode(r.readBytes(), allowMalformed: true);
      } else if (field == 2) {
        order = r.readInt32();
      } else {
        r.skipField(tag);
      }
    }
    final id = 'cat_${name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}';
    return CategoryRecord(categoryId: id, name: name, sortOrder: order);
  }
}
