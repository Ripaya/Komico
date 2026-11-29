import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'models.dart';

/// Offline-first Drift SQLite + FTS5 local database (Section 7).
/// Every reading action, history log, bookmark, and library edit commits
/// immediately (<50ms) to SQLite without blocking on network calls.
class KomaraDatabase extends GeneratedDatabase {
  KomaraDatabase(super.e);

  factory KomaraDatabase.inMemory() => KomaraDatabase(NativeDatabase.memory());

  static Future<KomaraDatabase> openPersistent() async {
    final dir = await getApplicationSupportDirectory();
    final dbFile = File(p.join(dir.path, 'komara.sqlite'));
    return KomaraDatabase(NativeDatabase.createInBackground(dbFile));
  }

  @override
  Iterable<TableInfo<Table, dynamic>> get allTables => const [];

  @override
  int get schemaVersion => 1;

  bool _initialized = false;

  Future<void> ensureInitialized() async {
    if (_initialized) return;
    await customStatement('PRAGMA foreign_keys = ON;');
    await customStatement('PRAGMA journal_mode = WAL;');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS works (
        work_key TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        alt_titles_json TEXT NOT NULL DEFAULT '[]',
        medium TEXT NOT NULL DEFAULT 'manga',
        status TEXT NOT NULL DEFAULT 'Ongoing',
        cover_url TEXT NOT NULL DEFAULT '',
        banner_url TEXT NOT NULL DEFAULT '',
        synopsis TEXT NOT NULL DEFAULT '',
        author TEXT NOT NULL DEFAULT '',
        artist TEXT NOT NULL DEFAULT '',
        genres_json TEXT NOT NULL DEFAULT '[]',
        vibe_tags_json TEXT NOT NULL DEFAULT '[]',
        source_id TEXT NOT NULL DEFAULT 'local_vault',
        source_url TEXT NOT NULL DEFAULT '',
        metadata_mode TEXT NOT NULL DEFAULT 'tracker',
        custom_overrides_json TEXT NOT NULL DEFAULT '{}',
        in_shelf INTEGER NOT NULL DEFAULT 0,
        tracker_status TEXT,
        personal_score REAL,
        preferred_reader_mode TEXT,
        added_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
    ''');

    await customStatement('''
      CREATE VIRTUAL TABLE IF NOT EXISTS works_fts USING fts5(
        work_key UNINDEXED,
        title,
        alt_titles,
        author,
        artist,
        genres
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS external_ids (
        work_key TEXT NOT NULL,
        provider TEXT NOT NULL,
        external_id TEXT NOT NULL,
        remote_status TEXT,
        remote_progress REAL,
        remote_score REAL,
        last_synced_at INTEGER,
        PRIMARY KEY (work_key, provider),
        FOREIGN KEY (work_key) REFERENCES works(work_key) ON DELETE CASCADE
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS units (
        unit_id TEXT PRIMARY KEY,
        work_key TEXT NOT NULL,
        unit_type TEXT NOT NULL DEFAULT 'chapter',
        unit_num REAL NOT NULL,
        volume_num REAL,
        title TEXT NOT NULL,
        scanlator TEXT NOT NULL DEFAULT '',
        url TEXT NOT NULL,
        uploaded_at INTEGER NOT NULL,
        is_read INTEGER NOT NULL DEFAULT 0,
        last_page_read INTEGER NOT NULL DEFAULT 0,
        total_pages INTEGER NOT NULL DEFAULT 0,
        is_bookmarked INTEGER NOT NULL DEFAULT 0,
        is_downloaded INTEGER NOT NULL DEFAULT 0,
        local_path TEXT,
        FOREIGN KEY (work_key) REFERENCES works(work_key) ON DELETE CASCADE
      );
    ''');
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_units_work_num ON units(work_key, unit_num DESC);',
    );

    await customStatement('''
      CREATE TABLE IF NOT EXISTS categories (
        category_id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        sort_order INTEGER NOT NULL DEFAULT 0,
        is_hidden INTEGER NOT NULL DEFAULT 0,
        sort_mode TEXT NOT NULL DEFAULT 'alphabetical',
        filter_flags INTEGER NOT NULL DEFAULT 0
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS work_categories (
        work_key TEXT NOT NULL,
        category_id TEXT NOT NULL,
        PRIMARY KEY (work_key, category_id),
        FOREIGN KEY (work_key) REFERENCES works(work_key) ON DELETE CASCADE,
        FOREIGN KEY (category_id) REFERENCES categories(category_id) ON DELETE CASCADE
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS reading_history (
        history_id INTEGER PRIMARY KEY AUTOINCREMENT,
        work_key TEXT NOT NULL,
        unit_id TEXT NOT NULL,
        read_at INTEGER NOT NULL,
        pages_read INTEGER NOT NULL DEFAULT 1,
        FOREIGN KEY (work_key) REFERENCES works(work_key) ON DELETE CASCADE,
        FOREIGN KEY (unit_id) REFERENCES units(unit_id) ON DELETE CASCADE
      );
    ''');
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_history_read_at ON reading_history(read_at DESC);',
    );

    await customStatement('''
      CREATE TABLE IF NOT EXISTS download_tasks (
        task_id TEXT PRIMARY KEY,
        work_key TEXT NOT NULL,
        unit_id TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'queued',
        progress REAL NOT NULL DEFAULT 0.0,
        queue_order INTEGER NOT NULL DEFAULT 0,
        error_msg TEXT,
        FOREIGN KEY (work_key) REFERENCES works(work_key) ON DELETE CASCADE,
        FOREIGN KEY (unit_id) REFERENCES units(unit_id) ON DELETE CASCADE
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS sync_policy (
        field_key TEXT PRIMARY KEY,
        label TEXT NOT NULL,
        local_only INTEGER NOT NULL DEFAULT 0,
        sync_trackers INTEGER NOT NULL DEFAULT 1,
        publish_social INTEGER NOT NULL DEFAULT 0
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS mutation_queue (
        mutation_id INTEGER PRIMARY KEY AUTOINCREMENT,
        target TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        retry_after INTEGER NOT NULL DEFAULT 0,
        attempts INTEGER NOT NULL DEFAULT 0
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS repo_stores (
        repo_url TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        format TEXT NOT NULL DEFAULT 'mangayomi',
        enabled INTEGER NOT NULL DEFAULT 1,
        trusted INTEGER NOT NULL DEFAULT 1,
        last_refreshed_at INTEGER
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS kv_settings (
        k TEXT PRIMARY KEY,
        v TEXT NOT NULL
      );
    ''');

    await _seedDefaultPoliciesAndCategories();
    _initialized = true;
  }

  Future<void> _seedDefaultPoliciesAndCategories() async {
    final defaultCategories = [
      ('default', 'Reading', 0, 0),
      ('planning', 'Plan to Read', 1, 0),
      ('completed', 'Completed', 2, 0),
    ];
    for (final c in defaultCategories) {
      await customStatement(
        'INSERT OR IGNORE INTO categories (category_id, name, sort_order, is_hidden) VALUES (?, ?, ?, ?);',
        [c.$1, c.$2, c.$3, c.$4],
      );
    }

    final defaultPolicies = [
      ('chapter_progress', 'Chapter Progress', 0, 1, 0),
      ('reading_status', 'Reading Status', 0, 1, 1),
      ('personal_scores', 'Personal Scores', 0, 1, 1),
      ('custom_categories_tags', 'Custom Categories & Tags', 1, 0, 0),
      ('start_finish_dates', 'Start / Finish Dates', 0, 1, 0),
      ('private_notes', 'Private Notes', 1, 0, 0),
      ('reading_history', 'Reading History', 1, 0, 0),
    ];
    for (final pRow in defaultPolicies) {
      await customStatement(
        'INSERT OR IGNORE INTO sync_policy (field_key, label, local_only, sync_trackers, publish_social) VALUES (?, ?, ?, ?, ?);',
        [pRow.$1, pRow.$2, pRow.$3, pRow.$4, pRow.$5],
      );
    }
  }

  // -------------------- Works & FTS5 DAO --------------------

  Future<void> upsertWork(WorkRecord work) async {
    await ensureInitialized();
    await customStatement(
      '''
      INSERT INTO works (
        work_key, title, alt_titles_json, medium, status, cover_url, banner_url,
        synopsis, author, artist, genres_json, vibe_tags_json, source_id, source_url,
        metadata_mode, custom_overrides_json, in_shelf, tracker_status, personal_score,
        preferred_reader_mode, added_at, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(work_key) DO UPDATE SET
        title = excluded.title,
        alt_titles_json = excluded.alt_titles_json,
        medium = excluded.medium,
        status = excluded.status,
        cover_url = excluded.cover_url,
        banner_url = excluded.banner_url,
        synopsis = excluded.synopsis,
        author = excluded.author,
        artist = excluded.artist,
        genres_json = excluded.genres_json,
        vibe_tags_json = excluded.vibe_tags_json,
        source_id = excluded.source_id,
        source_url = excluded.source_url,
        metadata_mode = excluded.metadata_mode,
        custom_overrides_json = excluded.custom_overrides_json,
        in_shelf = excluded.in_shelf,
        tracker_status = excluded.tracker_status,
        personal_score = excluded.personal_score,
        preferred_reader_mode = excluded.preferred_reader_mode,
        updated_at = excluded.updated_at;
      ''',
      [
        work.workKey,
        work.title,
        jsonEncode(work.altTitles),
        work.medium.name,
        work.status,
        work.coverUrl,
        work.bannerUrl,
        work.synopsis,
        work.author,
        work.artist,
        jsonEncode(work.genres),
        jsonEncode(work.vibeTags),
        work.sourceId,
        work.sourceUrl,
        work.metadataMode.name,
        jsonEncode(work.customOverrides),
        work.inShelf ? 1 : 0,
        work.trackerStatus,
        work.personalScore,
        work.preferredReaderMode?.name,
        work.addedAt,
        work.updatedAt,
      ],
    );

    await customStatement('DELETE FROM works_fts WHERE work_key = ?;', [work.workKey]);
    await customStatement(
      'INSERT INTO works_fts (work_key, title, alt_titles, author, artist, genres) VALUES (?, ?, ?, ?, ?, ?);',
      [
        work.workKey,
        work.displayTitle,
        work.altTitles.join(' '),
        work.displayAuthor,
        work.artist,
        work.genres.join(' '),
      ],
    );
  }

  Future<WorkRecord?> getWork(String workKey) async {
    await ensureInitialized();
    final rows = await customSelect(
      'SELECT * FROM works WHERE work_key = ? LIMIT 1;',
      variables: [Variable.withString(workKey)],
    ).get();
    if (rows.isEmpty) return null;
    return _mapWork(rows.first);
  }

  Future<List<WorkRecord>> getAllWorks({bool shelfOnly = false}) async {
    await ensureInitialized();
    final sql = shelfOnly
        ? 'SELECT * FROM works WHERE in_shelf = 1 ORDER BY updated_at DESC;'
        : 'SELECT * FROM works ORDER BY updated_at DESC;';
    final rows = await customSelect(sql).get();
    return rows.map(_mapWork).toList();
  }

  /// Fast FTS5 full-text search across titles, aliases, authors, artists, and genres.
  Future<List<WorkRecord>> searchWorksFts(String query) async {
    await ensureInitialized();
    final cleaned = query.trim().replaceAll('"', '').replaceAll("'", '');
    if (cleaned.isEmpty) return getAllWorks();
    final ftsQuery = cleaned.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).map((t) => '$t*').join(' ');
    final rows = await customSelect(
      '''
      SELECT w.*
      FROM works w
      INNER JOIN works_fts f ON w.work_key = f.work_key
      WHERE works_fts MATCH ?
      ORDER BY bm25(works_fts)
      LIMIT 60;
      ''',
      variables: [Variable.withString(ftsQuery)],
    ).get();
    return rows.map(_mapWork).toList();
  }

  Future<void> deleteWork(String workKey) async {
    await ensureInitialized();
    await customStatement('DELETE FROM works_fts WHERE work_key = ?;', [workKey]);
    await customStatement('DELETE FROM works WHERE work_key = ?;', [workKey]);
  }

  // -------------------- Units (Chapters / Episodes / Issues) --------------------

  Future<void> upsertUnits(List<UnitRecord> units) async {
    await ensureInitialized();
    await transaction(() async {
      for (final u in units) {
        await customStatement(
          '''
          INSERT INTO units (
            unit_id, work_key, unit_type, unit_num, volume_num, title, scanlator,
            url, uploaded_at, is_read, last_page_read, total_pages, is_bookmarked,
            is_downloaded, local_path
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
          ON CONFLICT(unit_id) DO UPDATE SET
            title = excluded.title,
            scanlator = excluded.scanlator,
            url = excluded.url,
            uploaded_at = excluded.uploaded_at,
            is_read = excluded.is_read,
            last_page_read = excluded.last_page_read,
            total_pages = excluded.total_pages,
            is_bookmarked = excluded.is_bookmarked,
            is_downloaded = excluded.is_downloaded,
            local_path = excluded.local_path;
          ''',
          [
            u.unitId,
            u.workKey,
            u.unitType,
            u.unitNum,
            u.volumeNum,
            u.title,
            u.scanlator,
            u.url,
            u.uploadedAt,
            u.isRead ? 1 : 0,
            u.lastPageRead,
            u.totalPages,
            u.isBookmarked ? 1 : 0,
            u.isDownloaded ? 1 : 0,
            u.localPath,
          ],
        );
      }
    });
  }

  Future<List<UnitRecord>> getUnitsForWork(String workKey, {bool ascending = false}) async {
    await ensureInitialized();
    final dir = ascending ? 'ASC' : 'DESC';
    final rows = await customSelect(
      'SELECT * FROM units WHERE work_key = ? ORDER BY unit_num $dir;',
      variables: [Variable.withString(workKey)],
    ).get();
    return rows.map(_mapUnit).toList();
  }

  Future<UnitRecord?> getUnit(String unitId) async {
    await ensureInitialized();
    final rows = await customSelect(
      'SELECT * FROM units WHERE unit_id = ? LIMIT 1;',
      variables: [Variable.withString(unitId)],
    ).get();
    return rows.isEmpty ? null : _mapUnit(rows.first);
  }

  Future<int> getUnreadCount(String workKey) async {
    await ensureInitialized();
    final row = await customSelect(
      'SELECT COUNT(1) AS cnt FROM units WHERE work_key = ? AND is_read = 0;',
      variables: [Variable.withString(workKey)],
    ).getSingle();
    return row.read<int>('cnt');
  }

  /// Records reading progress immediately to Drift SQLite.
  /// STRICT INCOGNITO ISOLATION (Constraint #7):
  /// When [incognito] is true, writes ZERO rows to `reading_history` and skips
  /// queuing any tracker/social mutations.
  Future<void> recordReadingProgress({
    required String workKey,
    required String unitId,
    required int pageIndex,
    required int totalPages,
    required bool markRead,
    required bool incognito,
  }) async {
    await ensureInitialized();
    final now = DateTime.now().millisecondsSinceEpoch;
    if (incognito) {
      // Strictly zero persistence to reading_history or tracker queues in Incognito Mode.
      return;
    }

    await customStatement(
      '''
      UPDATE units
      SET last_page_read = ?,
          total_pages = CASE WHEN ? > 0 THEN ? ELSE total_pages END,
          is_read = CASE WHEN ? = 1 THEN 1 ELSE is_read END
      WHERE unit_id = ?;
      ''',
      [pageIndex, totalPages, totalPages, markRead ? 1 : 0, unitId],
    );

    await customStatement(
      '''
      INSERT INTO reading_history (work_key, unit_id, read_at, pages_read)
      VALUES (?, ?, ?, ?);
      ''',
      [workKey, unitId, now, pageIndex + 1],
    );

    await customStatement(
      'UPDATE works SET updated_at = ? WHERE work_key = ?;',
      [now, workKey],
    );
  }

  Future<void> setUnitsRead(List<String> unitIds, bool isRead) async {
    if (unitIds.isEmpty) return;
    await ensureInitialized();
    await transaction(() async {
      for (final id in unitIds) {
        await customStatement(
          'UPDATE units SET is_read = ? WHERE unit_id = ?;',
          [isRead ? 1 : 0, id],
        );
      }
    });
  }

  Future<void> toggleUnitBookmark(String unitId, bool bookmarked) async {
    await ensureInitialized();
    await customStatement(
      'UPDATE units SET is_bookmarked = ? WHERE unit_id = ?;',
      [bookmarked ? 1 : 0, unitId],
    );
  }

  Future<void> markUnitDownloaded(String unitId, bool downloaded, {String? localPath}) async {
    await ensureInitialized();
    await customStatement(
      'UPDATE units SET is_downloaded = ?, local_path = ? WHERE unit_id = ?;',
      [downloaded ? 1 : 0, localPath, unitId],
    );
  }

  // -------------------- History DAO --------------------

  Future<List<ReadingHistoryEntry>> getHistory({String query = '', int limit = 200}) async {
    await ensureInitialized();
    final rows = await customSelect(
      '''
      SELECT h.history_id, h.work_key, h.unit_id, h.read_at, h.pages_read,
             w.title AS work_title, w.cover_url, w.source_id,
             u.unit_num, u.unit_type, u.title AS unit_title, u.last_page_read, u.total_pages
      FROM reading_history h
      INNER JOIN works w ON w.work_key = h.work_key
      INNER JOIN units u ON u.unit_id = h.unit_id
      WHERE (? = '' OR lower(w.title) LIKE '%' || lower(?) || '%' OR lower(u.title) LIKE '%' || lower(?) || '%')
      ORDER BY h.read_at DESC
      LIMIT ?;
      ''',
      variables: [
        Variable.withString(query.trim()),
        Variable.withString(query.trim()),
        Variable.withString(query.trim()),
        Variable.withInt(limit),
      ],
    ).get();

    return rows
        .map(
          (r) => ReadingHistoryEntry(
            historyId: r.read<int>('history_id'),
            workKey: r.read<String>('work_key'),
            unitId: r.read<String>('unit_id'),
            readAt: r.read<int>('read_at'),
            pagesRead: r.read<int>('pages_read'),
            workTitle: r.read<String>('work_title'),
            coverUrl: r.read<String>('cover_url'),
            sourceId: r.read<String>('source_id'),
            unitNum: r.read<double>('unit_num'),
            unitType: r.read<String>('unit_type'),
            unitTitle: r.read<String>('unit_title'),
            lastPageRead: r.read<int>('last_page_read'),
            totalPages: r.read<int>('total_pages'),
          ),
        )
        .toList();
  }

  Future<void> deleteHistoryEntry(int historyId) async {
    await ensureInitialized();
    await customStatement('DELETE FROM reading_history WHERE history_id = ?;', [historyId]);
  }

  Future<void> clearAllHistory() async {
    await ensureInitialized();
    await customStatement('DELETE FROM reading_history;');
  }

  // -------------------- Categories DAO --------------------

  Future<List<CategoryRecord>> getCategories({bool includeHidden = false}) async {
    await ensureInitialized();
    final sql = includeHidden
        ? 'SELECT * FROM categories ORDER BY sort_order ASC;'
        : 'SELECT * FROM categories WHERE is_hidden = 0 ORDER BY sort_order ASC;';
    final rows = await customSelect(sql).get();
    return rows
        .map(
          (r) => CategoryRecord(
            categoryId: r.read<String>('category_id'),
            name: r.read<String>('name'),
            sortOrder: r.read<int>('sort_order'),
            isHidden: r.read<int>('is_hidden') == 1,
            sortMode: r.read<String>('sort_mode'),
            filterFlags: r.read<int>('filter_flags'),
          ),
        )
        .toList();
  }

  Future<void> upsertCategory(CategoryRecord category) async {
    await ensureInitialized();
    await customStatement(
      '''
      INSERT INTO categories (category_id, name, sort_order, is_hidden, sort_mode, filter_flags)
      VALUES (?, ?, ?, ?, ?, ?)
      ON CONFLICT(category_id) DO UPDATE SET
        name = excluded.name,
        sort_order = excluded.sort_order,
        is_hidden = excluded.is_hidden,
        sort_mode = excluded.sort_mode,
        filter_flags = excluded.filter_flags;
      ''',
      [
        category.categoryId,
        category.name,
        category.sortOrder,
        category.isHidden ? 1 : 0,
        category.sortMode,
        category.filterFlags,
      ],
    );
  }

  Future<void> deleteCategory(String categoryId) async {
    await ensureInitialized();
    await customStatement('DELETE FROM categories WHERE category_id = ?;', [categoryId]);
  }

  Future<void> setWorkCategories(String workKey, List<String> categoryIds) async {
    await ensureInitialized();
    await transaction(() async {
      await customStatement('DELETE FROM work_categories WHERE work_key = ?;', [workKey]);
      for (final cid in categoryIds) {
        await customStatement(
          'INSERT OR IGNORE INTO work_categories (work_key, category_id) VALUES (?, ?);',
          [workKey, cid],
        );
      }
    });
  }

  Future<List<String>> getWorkCategoryIds(String workKey) async {
    await ensureInitialized();
    final rows = await customSelect(
      'SELECT category_id FROM work_categories WHERE work_key = ?;',
      variables: [Variable.withString(workKey)],
    ).get();
    return rows.map((r) => r.read<String>('category_id')).toList();
  }

  Future<List<WorkRecord>> getWorksInCategory(String categoryId) async {
    await ensureInitialized();
    final rows = await customSelect(
      '''
      SELECT w.* FROM works w
      INNER JOIN work_categories wc ON wc.work_key = w.work_key
      WHERE wc.category_id = ? AND w.in_shelf = 1
      ORDER BY w.updated_at DESC;
      ''',
      variables: [Variable.withString(categoryId)],
    ).get();
    return rows.map(_mapWork).toList();
  }

  // -------------------- Downloads DAO --------------------

  Future<List<DownloadTaskRecord>> getDownloadTasks() async {
    await ensureInitialized();
    final rows = await customSelect('SELECT * FROM download_tasks ORDER BY queue_order ASC;').get();
    return rows
        .map(
          (r) => DownloadTaskRecord(
            taskId: r.read<String>('task_id'),
            workKey: r.read<String>('work_key'),
            unitId: r.read<String>('unit_id'),
            status: DownloadStatus.values.firstWhere(
              (s) => s.name == r.read<String>('status'),
              orElse: () => DownloadStatus.queued,
            ),
            progress: r.read<double>('progress'),
            queueOrder: r.read<int>('queue_order'),
            errorMsg: r.readNullable<String>('error_msg'),
          ),
        )
        .toList();
  }

  Future<void> upsertDownloadTask(DownloadTaskRecord task) async {
    await ensureInitialized();
    await customStatement(
      '''
      INSERT INTO download_tasks (task_id, work_key, unit_id, status, progress, queue_order, error_msg)
      VALUES (?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(task_id) DO UPDATE SET
        status = excluded.status,
        progress = excluded.progress,
        queue_order = excluded.queue_order,
        error_msg = excluded.error_msg;
      ''',
      [
        task.taskId,
        task.workKey,
        task.unitId,
        task.status.name,
        task.progress,
        task.queueOrder,
        task.errorMsg,
      ],
    );
  }

  Future<void> deleteDownloadTask(String taskId) async {
    await ensureInitialized();
    await customStatement('DELETE FROM download_tasks WHERE task_id = ?;', [taskId]);
  }

  // -------------------- External IDs, Sync Policy, Mutations & Repos --------------------

  Future<void> upsertExternalId(ExternalIdRecord rec) async {
    await ensureInitialized();
    await customStatement(
      '''
      INSERT INTO external_ids (work_key, provider, external_id, remote_status, remote_progress, remote_score, last_synced_at)
      VALUES (?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(work_key, provider) DO UPDATE SET
        external_id = excluded.external_id,
        remote_status = excluded.remote_status,
        remote_progress = excluded.remote_progress,
        remote_score = excluded.remote_score,
        last_synced_at = excluded.last_synced_at;
      ''',
      [
        rec.workKey,
        rec.provider,
        rec.externalId,
        rec.remoteStatus,
        rec.remoteProgress,
        rec.remoteScore,
        rec.lastSyncedAt,
      ],
    );
  }

  Future<List<ExternalIdRecord>> getExternalIds(String workKey) async {
    await ensureInitialized();
    final rows = await customSelect(
      'SELECT * FROM external_ids WHERE work_key = ?;',
      variables: [Variable.withString(workKey)],
    ).get();
    return rows
        .map(
          (r) => ExternalIdRecord(
            workKey: r.read<String>('work_key'),
            provider: r.read<String>('provider'),
            externalId: r.read<String>('external_id'),
            remoteStatus: r.readNullable<String>('remote_status'),
            remoteProgress: r.readNullable<double>('remote_progress'),
            remoteScore: r.readNullable<double>('remote_score'),
            lastSyncedAt: r.readNullable<int>('last_synced_at'),
          ),
        )
        .toList();
  }

  Future<List<SyncPolicyRecord>> getSyncPolicies() async {
    await ensureInitialized();
    final rows = await customSelect('SELECT * FROM sync_policy ORDER BY rowid ASC;').get();
    return rows
        .map(
          (r) => SyncPolicyRecord(
            fieldKey: r.read<String>('field_key'),
            label: r.read<String>('label'),
            localOnly: r.read<int>('local_only') == 1,
            syncTrackers: r.read<int>('sync_trackers') == 1,
            publishSocial: r.read<int>('publish_social') == 1,
          ),
        )
        .toList();
  }

  Future<void> updateSyncPolicy(SyncPolicyRecord policy) async {
    await ensureInitialized();
    await customStatement(
      '''
      UPDATE sync_policy
      SET local_only = ?, sync_trackers = ?, publish_social = ?
      WHERE field_key = ?;
      ''',
      [
        policy.localOnly ? 1 : 0,
        policy.syncTrackers ? 1 : 0,
        policy.publishSocial ? 1 : 0,
        policy.fieldKey,
      ],
    );
  }

  Future<void> enqueueMutation(String target, Map<String, dynamic> payload, {int retryAfter = 0}) async {
    await ensureInitialized();
    await customStatement(
      'INSERT INTO mutation_queue (target, payload_json, retry_after, attempts) VALUES (?, ?, ?, 0);',
      [target, jsonEncode(payload), retryAfter],
    );
  }

  Future<List<MutationQueueRecord>> getPendingMutations({String? target}) async {
    await ensureInitialized();
    final now = DateTime.now().millisecondsSinceEpoch;
    final rows = target == null
        ? await customSelect(
            'SELECT * FROM mutation_queue WHERE retry_after <= ? ORDER BY mutation_id ASC;',
            variables: [Variable.withInt(now)],
          ).get()
        : await customSelect(
            'SELECT * FROM mutation_queue WHERE target = ? AND retry_after <= ? ORDER BY mutation_id ASC;',
            variables: [Variable.withString(target), Variable.withInt(now)],
          ).get();
    return rows
        .map(
          (r) => MutationQueueRecord(
            mutationId: r.read<int>('mutation_id'),
            target: r.read<String>('target'),
            payloadJson: r.read<String>('payload_json'),
            retryAfter: r.read<int>('retry_after'),
            attempts: r.read<int>('attempts'),
          ),
        )
        .toList();
  }

  Future<void> deleteMutation(int mutationId) async {
    await ensureInitialized();
    await customStatement('DELETE FROM mutation_queue WHERE mutation_id = ?;', [mutationId]);
  }

  Future<List<RepoStoreRecord>> getRepoStores() async {
    await ensureInitialized();
    final rows = await customSelect('SELECT * FROM repo_stores ORDER BY name ASC;').get();
    return rows
        .map(
          (r) => RepoStoreRecord(
            repoUrl: r.read<String>('repo_url'),
            name: r.read<String>('name'),
            format: r.read<String>('format'),
            enabled: r.read<int>('enabled') == 1,
            trusted: r.read<int>('trusted') == 1,
            lastRefreshedAt: r.readNullable<int>('last_refreshed_at'),
          ),
        )
        .toList();
  }

  Future<void> upsertRepoStore(RepoStoreRecord repo) async {
    await ensureInitialized();
    await customStatement(
      '''
      INSERT INTO repo_stores (repo_url, name, format, enabled, trusted, last_refreshed_at)
      VALUES (?, ?, ?, ?, ?, ?)
      ON CONFLICT(repo_url) DO UPDATE SET
        name = excluded.name,
        format = excluded.format,
        enabled = excluded.enabled,
        trusted = excluded.trusted,
        last_refreshed_at = excluded.last_refreshed_at;
      ''',
      [
        repo.repoUrl,
        repo.name,
        repo.format,
        repo.enabled ? 1 : 0,
        repo.trusted ? 1 : 0,
        repo.lastRefreshedAt,
      ],
    );
  }

  Future<void> deleteRepoStore(String repoUrl) async {
    await ensureInitialized();
    await customStatement('DELETE FROM repo_stores WHERE repo_url = ?;', [repoUrl]);
  }

  Future<String?> getSetting(String key) async {
    await ensureInitialized();
    final rows = await customSelect(
      'SELECT v FROM kv_settings WHERE k = ? LIMIT 1;',
      variables: [Variable.withString(key)],
    ).get();
    return rows.isEmpty ? null : rows.first.read<String>('v');
  }

  Future<void> setSetting(String key, String value) async {
    await ensureInitialized();
    await customStatement(
      'INSERT INTO kv_settings (k, v) VALUES (?, ?) ON CONFLICT(k) DO UPDATE SET v = excluded.v;',
      [key, value],
    );
  }

  Future<Map<String, String>> getAllSettings() async {
    await ensureInitialized();
    final rows = await customSelect('SELECT k, v FROM kv_settings;').get();
    return {for (final r in rows) r.read<String>('k'): r.read<String>('v')};
  }

  /// Storage maintenance: compact SQLite database.
  Future<void> vacuum() async {
    await ensureInitialized();
    await customStatement('VACUUM;');
  }

  /// Wipes all user data (used by backup round-trip restore & factory reset).
  Future<void> wipeUserData() async {
    await ensureInitialized();
    await transaction(() async {
      await customStatement('DELETE FROM reading_history;');
      await customStatement('DELETE FROM download_tasks;');
      await customStatement('DELETE FROM work_categories;');
      await customStatement('DELETE FROM external_ids;');
      await customStatement('DELETE FROM units;');
      await customStatement('DELETE FROM works_fts;');
      await customStatement('DELETE FROM works;');
      await customStatement('DELETE FROM categories;');
      await customStatement('DELETE FROM repo_stores;');
      await customStatement('DELETE FROM mutation_queue;');
    });
    await _seedDefaultPoliciesAndCategories();
  }

  WorkRecord _mapWork(QueryRow r) {
    List<String> decodeList(String raw) {
      try {
        return (jsonDecode(raw) as List).map((e) => e.toString()).toList();
      } catch (_) {
        return const [];
      }
    }

    Map<String, dynamic> decodeMap(String raw) {
      try {
        return (jsonDecode(raw) as Map).cast<String, dynamic>();
      } catch (_) {
        return const {};
      }
    }

    final prefMode = r.readNullable<String>('preferred_reader_mode');
    return WorkRecord(
      workKey: r.read<String>('work_key'),
      title: r.read<String>('title'),
      altTitles: decodeList(r.read<String>('alt_titles_json')),
      medium: WorkMedium.fromWire(r.read<String>('medium')),
      status: r.read<String>('status'),
      coverUrl: r.read<String>('cover_url'),
      bannerUrl: r.read<String>('banner_url'),
      synopsis: r.read<String>('synopsis'),
      author: r.read<String>('author'),
      artist: r.read<String>('artist'),
      genres: decodeList(r.read<String>('genres_json')),
      vibeTags: decodeList(r.read<String>('vibe_tags_json')),
      sourceId: r.read<String>('source_id'),
      sourceUrl: r.read<String>('source_url'),
      metadataMode: MetadataMode.fromWire(r.read<String>('metadata_mode')),
      customOverrides: decodeMap(r.read<String>('custom_overrides_json')),
      inShelf: r.read<int>('in_shelf') == 1,
      trackerStatus: r.readNullable<String>('tracker_status'),
      personalScore: r.readNullable<double>('personal_score'),
      preferredReaderMode: prefMode != null ? ReaderMode.fromWire(prefMode) : null,
      addedAt: r.read<int>('added_at'),
      updatedAt: r.read<int>('updated_at'),
    );
  }

  UnitRecord _mapUnit(QueryRow r) => UnitRecord(
        unitId: r.read<String>('unit_id'),
        workKey: r.read<String>('work_key'),
        unitType: r.read<String>('unit_type'),
        unitNum: r.read<double>('unit_num'),
        volumeNum: r.readNullable<double>('volume_num'),
        title: r.read<String>('title'),
        scanlator: r.read<String>('scanlator'),
        url: r.read<String>('url'),
        uploadedAt: r.read<int>('uploaded_at'),
        isRead: r.read<int>('is_read') == 1,
        lastPageRead: r.read<int>('last_page_read'),
        totalPages: r.read<int>('total_pages'),
        isBookmarked: r.read<int>('is_bookmarked') == 1,
        isDownloaded: r.read<int>('is_downloaded') == 1,
        localPath: r.readNullable<String>('local_path'),
      );
}
