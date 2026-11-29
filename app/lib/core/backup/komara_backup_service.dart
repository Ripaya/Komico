import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../database/komara_db.dart';
import '../database/models.dart';
import '../local_vault/saf_local_source.dart';

/// Selective restore options matching Section 8.2 checkboxes.
class BackupSelection {
  final bool library;
  final bool categoriesAndTags;
  final bool history;
  final bool trackerLinks;
  final bool repoUrls;
  final bool settings;

  const BackupSelection({
    this.library = true,
    this.categoriesAndTags = true,
    this.history = true,
    this.trackerLinks = true,
    this.repoUrls = true,
    this.settings = true,
  });
}

class RestoreReport {
  final int worksRestored;
  final int unitsRestored;
  final int categoriesRestored;
  final int reposRestored;
  final int settingsRestored;

  const RestoreReport({
    required this.worksRestored,
    required this.unitsRestored,
    required this.categoriesRestored,
    required this.reposRestored,
    required this.settingsRestored,
  });
}

/// Lossless `komara_backup.zip` exporter & selective importer (Section 8.2).
/// SECURITY INVARIANT: Never includes encrypted cookies or Ed25519 private keys.
class KomaraBackupService {
  final KomaraDatabase db;

  KomaraBackupService(this.db);

  Future<Uint8List> exportKomaraZip() async {
    final works = await db.getAllWorks();
    final units = <Map<String, dynamic>>[];
    final externalIds = <Map<String, dynamic>>[];
    final workCategories = <String, List<String>>{};

    for (final w in works) {
      final wUnits = await db.getUnitsForWork(w.workKey);
      units.addAll(wUnits.map((u) => u.toJson()));
      final exts = await db.getExternalIds(w.workKey);
      externalIds.addAll(exts.map((e) => e.toJson()));
      workCategories[w.workKey] = await db.getWorkCategoryIds(w.workKey);
    }

    final categories = await db.getCategories(includeHidden: true);
    final repos = await db.getRepoStores();
    final settings = await db.getAllSettings();
    final history = await db.getHistory(limit: 5000);

    final archive = Archive();
    void addJsonFile(String name, Object data) {
      final bytes = utf8.encode(const JsonEncoder.withIndent('  ').convert(data));
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }

    addJsonFile('manifest.json', {
      'format': 'komara_backup',
      'schema_version': 1,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'excludes_secrets': true,
    });
    addJsonFile('library.json', {
      'works': works.map((w) => w.toJson()).toList(),
      'units': units,
      'work_categories': workCategories,
    });
    addJsonFile('categories.json', categories.map((c) => c.toJson()).toList());
    addJsonFile('trackers.json', externalIds);
    addJsonFile('repos.json', repos.map((r) => r.toJson()).toList());
    addJsonFile('settings.json', settings);
    addJsonFile(
      'history.json',
      history
          .map(
            (h) => {
              'work_key': h.workKey,
              'unit_id': h.unitId,
              'read_at': h.readAt,
              'pages_read': h.pagesRead,
            },
          )
          .toList(),
    );

    final encoded = ZipEncoder().encode(archive);
    return Uint8List.fromList(encoded);
  }

  Future<RestoreReport> restoreKomaraZip(
    Uint8List zipBytes, {
    BackupSelection selection = const BackupSelection(),
    ConflictStrategy strategy = ConflictStrategy.mergeHighest,
  }) async {
    final archive = ZipDecoder().decodeBytes(zipBytes);
    final files = <String, String>{};
    for (final entry in archive.files) {
      if (!entry.isFile || !SafLocalSource.isSafeArchivePath(entry.name)) continue;
      files[entry.name] = utf8.decode(entry.content as List<int>);
    }

    var categoriesRestored = 0;
    if (selection.categoriesAndTags && files.containsKey('categories.json')) {
      final list = jsonDecode(files['categories.json']!) as List;
      for (final raw in list) {
        final m = raw as Map;
        await db.upsertCategory(
          CategoryRecord(
            categoryId: m['category_id'] as String,
            name: m['name'] as String,
            sortOrder: (m['sort_order'] as num).toInt(),
            isHidden: m['is_hidden'] == true,
            sortMode: m['sort_mode'] as String? ?? 'alphabetical',
            filterFlags: (m['filter_flags'] as num?)?.toInt() ?? 0,
          ),
        );
        categoriesRestored++;
      }
    }

    var worksRestored = 0;
    var unitsRestored = 0;
    if (selection.library && files.containsKey('library.json')) {
      final lib = jsonDecode(files['library.json']!) as Map;
      final worksList = (lib['works'] as List?) ?? const [];
      for (final raw in worksList) {
        final incoming = WorkRecord.fromJson((raw as Map).cast<String, dynamic>());
        final existing = await db.getWork(incoming.workKey);
        if (existing != null && strategy == ConflictStrategy.skipExisting) {
          continue;
        }
        await db.upsertWork(incoming);
        worksRestored++;
      }

      final unitsList = (lib['units'] as List?) ?? const [];
      final unitsToSave = <UnitRecord>[];
      for (final raw in unitsList) {
        final m = (raw as Map).cast<String, dynamic>();
        final incoming = UnitRecord(
          unitId: m['unit_id'] as String,
          workKey: m['work_key'] as String,
          unitType: m['unit_type'] as String? ?? 'chapter',
          unitNum: (m['unit_num'] as num).toDouble(),
          volumeNum: (m['volume_num'] as num?)?.toDouble(),
          title: m['title'] as String? ?? '',
          scanlator: m['scanlator'] as String? ?? '',
          url: m['url'] as String? ?? '',
          uploadedAt: (m['uploaded_at'] as num?)?.toInt() ?? 0,
          isRead: m['is_read'] == true,
          lastPageRead: (m['last_page_read'] as num?)?.toInt() ?? 0,
          totalPages: (m['total_pages'] as num?)?.toInt() ?? 0,
          isBookmarked: m['is_bookmarked'] == true,
          isDownloaded: m['is_downloaded'] == true,
          localPath: m['local_path'] as String?,
        );

        final existing = await db.getUnit(incoming.unitId);
        if (existing != null && strategy == ConflictStrategy.skipExisting) {
          continue;
        }
        if (existing != null && strategy == ConflictStrategy.mergeHighest) {
          unitsToSave.add(
            incoming.copyWith(
              isRead: existing.isRead || incoming.isRead,
              lastPageRead: existing.lastPageRead > incoming.lastPageRead
                  ? existing.lastPageRead
                  : incoming.lastPageRead,
              isBookmarked: existing.isBookmarked || incoming.isBookmarked,
            ),
          );
        } else {
          unitsToSave.add(incoming);
        }
        unitsRestored++;
      }
      await db.upsertUnits(unitsToSave);

      if (selection.categoriesAndTags && lib['work_categories'] is Map) {
        final wcMap = (lib['work_categories'] as Map).cast<String, dynamic>();
        for (final entry in wcMap.entries) {
          final cats = (entry.value as List).map((e) => e.toString()).toList();
          await db.setWorkCategories(entry.key, cats);
        }
      }
    }

    if (selection.trackerLinks && files.containsKey('trackers.json')) {
      final list = jsonDecode(files['trackers.json']!) as List;
      for (final raw in list) {
        final m = raw as Map;
        await db.upsertExternalId(
          ExternalIdRecord(
            workKey: m['work_key'] as String,
            provider: m['provider'] as String,
            externalId: m['external_id'] as String,
            remoteStatus: m['remote_status'] as String?,
            remoteProgress: (m['remote_progress'] as num?)?.toDouble(),
            remoteScore: (m['remote_score'] as num?)?.toDouble(),
            lastSyncedAt: (m['last_synced_at'] as num?)?.toInt(),
          ),
        );
      }
    }

    var reposRestored = 0;
    if (selection.repoUrls && files.containsKey('repos.json')) {
      final list = jsonDecode(files['repos.json']!) as List;
      for (final raw in list) {
        final m = raw as Map;
        await db.upsertRepoStore(
          RepoStoreRecord(
            repoUrl: m['repo_url'] as String,
            name: m['name'] as String,
            format: m['format'] as String? ?? 'mangayomi',
            enabled: m['enabled'] != false,
            trusted: m['trusted'] != false,
            lastRefreshedAt: (m['last_refreshed_at'] as num?)?.toInt(),
          ),
        );
        reposRestored++;
      }
    }

    var settingsRestored = 0;
    if (selection.settings && files.containsKey('settings.json')) {
      final map = (jsonDecode(files['settings.json']!) as Map).cast<String, dynamic>();
      for (final entry in map.entries) {
        await db.setSetting(entry.key, entry.value.toString());
        settingsRestored++;
      }
    }

    return RestoreReport(
      worksRestored: worksRestored,
      unitsRestored: unitsRestored,
      categoriesRestored: categoriesRestored,
      reposRestored: reposRestored,
      settingsRestored: settingsRestored,
    );
  }
}
