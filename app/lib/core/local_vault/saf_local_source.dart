import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import '../extensions/content_source.dart';
import 'comic_info_parser.dart';

/// Local Vault (BYOC) ContentSource (Section 5.4).
/// Scans a user-selected directory for `.cbz`, `.cbr`, `.zip`, `.epub`, `.pdf`,
/// and raw image folders, parses `ComicInfo.xml`, writes `.nomedia` automatically,
/// and sanitizes archive paths against Zip Slip traversal.
class SafLocalSource implements ContentSource {
  Directory? vaultRoot;

  SafLocalSource({this.vaultRoot});

  static const Set<String> _imageExts = {'.jpg', '.jpeg', '.png', '.webp', '.gif', '.avif'};
  static const Set<String> _archiveExts = {'.cbz', '.zip', '.cbr', '.epub', '.pdf'};

  @override
  String get id => 'local_vault';

  @override
  String get name => 'Local Vault';

  @override
  String get lang => 'all';

  @override
  SourceOrigin get origin => SourceOrigin.localVault;

  @override
  bool get supportsLatest => true;

  @override
  bool get isNsfw => false;

  /// Ensures `.nomedia` exists in the vault root so Android Gallery never indexes panels.
  Future<void> ensureNomedia(Directory dir) async {
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final nomedia = File(p.join(dir.path, '.nomedia'));
    if (!await nomedia.exists()) {
      await nomedia.create();
    }
  }

  /// Sanitizes an archive entry filename to prevent Zip Slip path traversal.
  static bool isSafeArchivePath(String entryName) {
    final normalized = p.posix.normalize(entryName.replaceAll('\\', '/'));
    if (normalized.startsWith('/') || normalized.startsWith('..') || normalized.contains('/../')) {
      return false;
    }
    return true;
  }

  Future<void> setVaultDirectory(Directory dir) async {
    vaultRoot = dir;
    await ensureNomedia(dir);
  }

  @override
  Future<WorkPage> getPopular(int page) async {
    if (page > 1 || vaultRoot == null || !await vaultRoot!.exists()) {
      return const WorkPage(items: [], hasNextPage: false);
    }
    await ensureNomedia(vaultRoot!);
    final items = <WorkSummary>[];
    final entities = await vaultRoot!.list(followLinks: false).toList();
    entities.sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));

    for (final entity in entities) {
      final base = p.basename(entity.path);
      if (base.startsWith('.')) continue;

      if (entity is Directory) {
        items.add(WorkSummary(title: base, url: entity.path));
      } else if (entity is File && _archiveExts.contains(p.extension(base).toLowerCase())) {
        items.add(WorkSummary(title: p.basenameWithoutExtension(base), url: entity.path));
      }
    }
    return WorkPage(items: items, hasNextPage: false);
  }

  @override
  Future<WorkPage> getLatestUpdates(int page) => getPopular(page);

  @override
  Future<WorkPage> search(String query, int page, List<SourceFilter> filters) async {
    final all = await getPopular(page);
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return all;
    return WorkPage(
      items: all.items.where((i) => i.title.toLowerCase().contains(q)).toList(),
      hasNextPage: false,
    );
  }

  @override
  Future<WorkDetail> getWorkDetail(String workUrl) async {
    final file = File(workUrl);
    ComicInfoMetadata meta = const ComicInfoMetadata();

    if (await file.exists() && _isZipLike(workUrl)) {
      meta = await _readComicInfoFromZip(file);
    } else {
      final dir = Directory(workUrl);
      if (await dir.exists()) {
        final xmlFile = File(p.join(dir.path, 'ComicInfo.xml'));
        if (await xmlFile.exists()) {
          meta = ComicInfoMetadata.parse(await xmlFile.readAsString());
        } else {
          final archives = dir
              .listSync()
              .whereType<File>()
              .where((f) => _isZipLike(f.path))
              .toList();
          if (archives.isNotEmpty) {
            meta = await _readComicInfoFromZip(archives.first);
          }
        }
      }
    }

    final fallbackTitle = p.basenameWithoutExtension(workUrl);
    return WorkDetail(
      title: meta.series ?? meta.title ?? fallbackTitle,
      url: workUrl,
      synopsis: meta.summary ?? 'Local Vault archive stored on-device.',
      author: meta.writer ?? 'Local Archive',
      artist: meta.penciller ?? '',
      status: 'Local',
      genres: meta.genres,
    );
  }

  @override
  Future<List<UnitItem>> getUnitList(String workUrl) async {
    final file = File(workUrl);
    if (await file.exists()) {
      final meta = _isZipLike(workUrl) ? await _readComicInfoFromZip(file) : const ComicInfoMetadata();
      final stat = await file.stat();
      return [
        UnitItem(
          title: meta.title ?? p.basenameWithoutExtension(workUrl),
          url: workUrl,
          unitNum: meta.number ?? 1.0,
          scanlator: 'Local Vault',
          uploadedAt: stat.modified.millisecondsSinceEpoch,
        ),
      ];
    }

    final dir = Directory(workUrl);
    if (!await dir.exists()) return const [];
    final children = await dir.list(followLinks: false).toList();
    children.sort((a, b) => _naturalCompare(p.basename(a.path), p.basename(b.path)));

    final units = <UnitItem>[];
    var idx = 1.0;
    for (final entity in children) {
      final name = p.basename(entity.path);
      if (name.startsWith('.')) continue;

      if (entity is File && _archiveExts.contains(p.extension(name).toLowerCase())) {
        final stat = await entity.stat();
        final meta = _isZipLike(entity.path) ? await _readComicInfoFromZip(entity) : const ComicInfoMetadata();
        units.add(
          UnitItem(
            title: meta.title ?? p.basenameWithoutExtension(name),
            url: entity.path,
            unitNum: meta.number ?? _extractChapterNumber(name) ?? idx,
            scanlator: 'Local Vault',
            uploadedAt: stat.modified.millisecondsSinceEpoch,
          ),
        );
        idx += 1.0;
      } else if (entity is Directory) {
        final stat = await entity.stat();
        units.add(
          UnitItem(
            title: name,
            url: entity.path,
            unitNum: _extractChapterNumber(name) ?? idx,
            scanlator: 'Local Folder',
            uploadedAt: stat.modified.millisecondsSinceEpoch,
          ),
        );
        idx += 1.0;
      }
    }

    // If directory contains raw images directly, treat the directory itself as Chapter 1.
    if (units.isEmpty) {
      final hasImages = children.whereType<File>().any(
            (f) => _imageExts.contains(p.extension(f.path).toLowerCase()),
          );
      if (hasImages) {
        units.add(
          UnitItem(
            title: p.basename(dir.path),
            url: dir.path,
            unitNum: 1.0,
            scanlator: 'Local Folder',
            uploadedAt: DateTime.now().millisecondsSinceEpoch,
          ),
        );
      }
    }

    return units.reversed.toList();
  }

  @override
  Future<List<ReaderPage>> getPageList(String unitUrl) async {
    final file = File(unitUrl);
    if (await file.exists() && _isZipLike(unitUrl)) {
      final bytes = await file.readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);
      final imageEntries = archive.files.where((f) {
        if (!f.isFile || !isSafeArchivePath(f.name)) return false;
        return _imageExts.contains(p.extension(f.name).toLowerCase());
      }).toList()
        ..sort((a, b) => _naturalCompare(a.name, b.name));

      return imageEntries.asMap().entries.map((entry) {
        final data = Uint8List.fromList(entry.value.content);
        return ReaderPage(index: entry.key, memoryBytes: data);
      }).toList();
    }

    final dir = Directory(unitUrl);
    if (await dir.exists()) {
      final files = (await dir.list().toList())
          .whereType<File>()
          .where((f) => _imageExts.contains(p.extension(f.path).toLowerCase()))
          .toList()
        ..sort((a, b) => _naturalCompare(p.basename(a.path), p.basename(b.path)));
      return files
          .asMap()
          .entries
          .map((entry) => ReaderPage(index: entry.key, localFilePath: entry.value.path))
          .toList();
    }

    return const [];
  }

  @override
  Map<String, String> getImageHeaders(String imageUrl) => const {};

  bool _isZipLike(String path) {
    final ext = p.extension(path).toLowerCase();
    return ext == '.cbz' || ext == '.zip' || ext == '.epub';
  }

  Future<ComicInfoMetadata> _readComicInfoFromZip(File file) async {
    try {
      final archive = ZipDecoder().decodeBytes(await file.readAsBytes());
      for (final entry in archive.files) {
        if (entry.isFile &&
            isSafeArchivePath(entry.name) &&
            p.basename(entry.name).toLowerCase() == 'comicinfo.xml') {
          final xmlStr = utf8.decode(entry.content as List<int>, allowMalformed: true);
          return ComicInfoMetadata.parse(xmlStr);
        }
      }
    } catch (_) {}
    return const ComicInfoMetadata();
  }

  static double? _extractChapterNumber(String name) {
    final m = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(name);
    return m != null ? double.tryParse(m.group(1)!) : null;
  }

  static int _naturalCompare(String a, String b) {
    final reg = RegExp(r'(\d+|\D+)');
    final aParts = reg.allMatches(a.toLowerCase()).map((m) => m.group(0)!).toList();
    final bParts = reg.allMatches(b.toLowerCase()).map((m) => m.group(0)!).toList();
    final len = aParts.length < bParts.length ? aParts.length : bParts.length;
    for (int i = 0; i < len; i++) {
      final aNum = int.tryParse(aParts[i]);
      final bNum = int.tryParse(bParts[i]);
      if (aNum != null && bNum != null) {
        final cmp = aNum.compareTo(bNum);
        if (cmp != 0) return cmp;
      } else {
        final cmp = aParts[i].compareTo(bParts[i]);
        if (cmp != 0) return cmp;
      }
    }
    return aParts.length.compareTo(bParts.length);
  }
}
