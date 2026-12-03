import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'models.dart';

/// Drift-backed SQLite database for Komico.
/// Stores library entries, reading history, download queue, canonical series index,
/// extension repositories, installed Mangayomi script extensions, and AniList cache.
/// Uses parameterized Drift statements directly so no code-generation step can break builds.
class KomicoDatabase extends GeneratedDatabase {
  KomicoDatabase(super.executor);

  factory KomicoDatabase.openDefault() {
    return KomicoDatabase(
      LazyDatabase(() async {
        final dir = await getApplicationDocumentsDirectory();
        final file = File(p.join(dir.path, 'komico_vault.sqlite'));
        return NativeDatabase.createInBackground(file);
      }),
    );
  }

  factory KomicoDatabase.inMemory() {
    return KomicoDatabase(NativeDatabase.memory());
  }

  @override
  int get schemaVersion => 1;

  @override
  Iterable<TableInfo<Table, dynamic>> get allTables => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await customStatement('''
            CREATE TABLE IF NOT EXISTS library_entries (
              canonical_id TEXT NOT NULL,
              source_id TEXT NOT NULL,
              series_url TEXT NOT NULL,
              title TEXT NOT NULL,
              shelf TEXT NOT NULL DEFAULT 'Reading',
              cover_url TEXT,
              format TEXT NOT NULL DEFAULT 'manga',
              is_downloaded INTEGER NOT NULL DEFAULT 0,
              upscaler_override TEXT,
              added_at TEXT NOT NULL,
              updated_at TEXT NOT NULL,
              PRIMARY KEY (canonical_id, source_id)
            );
          ''');

          await customStatement('''
            CREATE TABLE IF NOT EXISTS reading_history (
              canonical_id TEXT NOT NULL,
              source_id TEXT NOT NULL,
              chapter_url TEXT NOT NULL,
              chapter_number REAL NOT NULL DEFAULT 1.0,
              page_index INTEGER NOT NULL DEFAULT 0,
              total_pages INTEGER NOT NULL DEFAULT 1,
              series_title TEXT NOT NULL DEFAULT '',
              series_url TEXT NOT NULL DEFAULT '',
              chapter_title TEXT NOT NULL DEFAULT '',
              cover_url TEXT,
              updated_at TEXT NOT NULL,
              PRIMARY KEY (canonical_id, source_id, chapter_url)
            );
          ''');

          await customStatement('''
            CREATE TABLE IF NOT EXISTS download_queue (
              id TEXT PRIMARY KEY,
              canonical_id TEXT NOT NULL,
              source_id TEXT NOT NULL,
              series_title TEXT NOT NULL,
              chapter_url TEXT NOT NULL,
              chapter_title TEXT NOT NULL,
              chapter_number REAL NOT NULL DEFAULT 1.0,
              status TEXT NOT NULL DEFAULT 'queued',
              downloaded_pages INTEGER NOT NULL DEFAULT 0,
              total_pages INTEGER NOT NULL DEFAULT 0,
              retry_count INTEGER NOT NULL DEFAULT 0,
              local_dir TEXT,
              error_message TEXT,
              updated_at TEXT NOT NULL
            );
          ''');

          await customStatement('''
            CREATE TABLE IF NOT EXISTS canonical_series_index (
              canonical_id TEXT PRIMARY KEY,
              normalized_title TEXT NOT NULL,
              display_title TEXT NOT NULL,
              synonyms_json TEXT NOT NULL DEFAULT '[]',
              format TEXT NOT NULL DEFAULT 'manga',
              cover_url TEXT,
              description TEXT,
              genres_json TEXT NOT NULL DEFAULT '[]',
              updated_at TEXT NOT NULL
            );
          ''');

          await customStatement('''
            CREATE TABLE IF NOT EXISTS extension_repos (
              id TEXT PRIMARY KEY,
              name TEXT NOT NULL,
              index_url TEXT NOT NULL UNIQUE,
              repo_type TEXT NOT NULL DEFAULT 'mihon',
              enabled INTEGER NOT NULL DEFAULT 1,
              last_refreshed_at TEXT
            );
          ''');

          await customStatement('''
            CREATE TABLE IF NOT EXISTS installed_scripts (
              id TEXT PRIMARY KEY,
              name TEXT NOT NULL,
              lang TEXT NOT NULL,
              runtime_type TEXT NOT NULL,
              version TEXT NOT NULL,
              base_url TEXT NOT NULL,
              source_code TEXT NOT NULL,
              icon_url TEXT,
              enabled INTEGER NOT NULL DEFAULT 1
            );
          ''');

          await customStatement('''
            CREATE TABLE IF NOT EXISTS kv_store (
              key TEXT PRIMARY KEY,
              value TEXT NOT NULL,
              updated_at TEXT NOT NULL
            );
          ''');

          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_history_updated ON reading_history(updated_at DESC);',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_library_shelf ON library_entries(shelf, updated_at DESC);',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_canonical_norm ON canonical_series_index(normalized_title);',
          );
        },
      );

  // ---------------------------------------------------------------------------
  // Key-Value Store (Profile, Preferences, Onboarding Status, Metadata Cache)
  // ---------------------------------------------------------------------------

  Future<String?> getKv(String key) async {
    final rows = await customSelect(
      'SELECT value FROM kv_store WHERE key = ?',
      variables: [Variable.withString(key)],
    ).get();
    if (rows.isEmpty) return null;
    return rows.first.read<String>('value');
  }

  Future<void> setKv(String key, String value) async {
    await customStatement(
      '''
      INSERT INTO kv_store (key, value, updated_at)
      VALUES (?, ?, ?)
      ON CONFLICT(key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at
      ''',
      [key, value, DateTime.now().toUtc().toIso8601String()],
    );
  }

  Future<void> deleteKv(String key) async {
    await customStatement('DELETE FROM kv_store WHERE key = ?', [key]);
  }

  // ---------------------------------------------------------------------------
  // Library Operations
  // ---------------------------------------------------------------------------

  Future<List<LibraryEntry>> getLibraryEntries({String? shelf}) async {
    final rows = shelf == null || shelf == 'All'
        ? await customSelect('SELECT * FROM library_entries ORDER BY updated_at DESC').get()
        : shelf == 'Downloaded'
            ? await customSelect(
                'SELECT * FROM library_entries WHERE is_downloaded = 1 ORDER BY updated_at DESC',
              ).get()
            : await customSelect(
                'SELECT * FROM library_entries WHERE shelf = ? ORDER BY updated_at DESC',
                variables: [Variable.withString(shelf)],
              ).get();

    return rows.map(_rowToLibraryEntry).toList();
  }

  Future<void> upsertLibraryEntry(LibraryEntry entry) async {
    final now = (entry.updatedAt ?? DateTime.now().toUtc()).toUtc().toIso8601String();
    await customStatement(
      '''
      INSERT INTO library_entries (
        canonical_id, source_id, series_url, title, shelf, cover_url,
        format, is_downloaded, upscaler_override, added_at, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(canonical_id, source_id) DO UPDATE SET
        series_url = excluded.series_url,
        title = excluded.title,
        shelf = excluded.shelf,
        cover_url = COALESCE(excluded.cover_url, library_entries.cover_url),
        format = excluded.format,
        is_downloaded = excluded.is_downloaded,
        upscaler_override = excluded.upscaler_override,
        updated_at = excluded.updated_at
      ''',
      [
        entry.canonicalId,
        entry.sourceId,
        entry.seriesUrl,
        entry.title,
        entry.shelf,
        entry.coverUrl,
        entry.format.key,
        entry.isDownloaded ? 1 : 0,
        entry.upscalerOverride?.name,
        entry.addedAt.toUtc().toIso8601String(),
        now,
      ],
    );
  }

  Future<void> removeLibraryEntry(String canonicalId, String sourceId) async {
    await customStatement(
      'DELETE FROM library_entries WHERE canonical_id = ? AND source_id = ?',
      [canonicalId, sourceId],
    );
  }

  Future<void> setLibraryDownloaded(
    String canonicalId,
    String sourceId,
    bool isDownloaded,
  ) async {
    await customStatement(
      '''
      UPDATE library_entries
      SET is_downloaded = ?, updated_at = ?
      WHERE canonical_id = ? AND source_id = ?
      ''',
      [
        isDownloaded ? 1 : 0,
        DateTime.now().toUtc().toIso8601String(),
        canonicalId,
        sourceId,
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Reading History Operations
  // ---------------------------------------------------------------------------

  Future<List<HistoryItem>> getHistory({int limit = 100}) async {
    final rows = await customSelect(
      'SELECT * FROM reading_history ORDER BY updated_at DESC LIMIT ?',
      variables: [Variable.withInt(limit)],
    ).get();
    return rows.map(_rowToHistoryItem).toList();
  }

  Future<HistoryItem?> getMostRecentHistory() async {
    final items = await getHistory(limit: 1);
    return items.isEmpty ? null : items.first;
  }

  Future<void> upsertHistory(HistoryItem item) async {
    await customStatement(
      '''
      INSERT INTO reading_history (
        canonical_id, source_id, chapter_url, chapter_number, page_index,
        total_pages, series_title, series_url, chapter_title, cover_url, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(canonical_id, source_id, chapter_url) DO UPDATE SET
        chapter_number = excluded.chapter_number,
        page_index = excluded.page_index,
        total_pages = excluded.total_pages,
        series_title = excluded.series_title,
        series_url = excluded.series_url,
        chapter_title = excluded.chapter_title,
        cover_url = COALESCE(excluded.cover_url, reading_history.cover_url),
        updated_at = excluded.updated_at
      ''',
      [
        item.canonicalId,
        item.sourceId,
        item.chapterUrl,
        item.chapterNumber,
        item.pageIndex,
        item.totalPages,
        item.seriesTitle,
        item.seriesUrl,
        item.chapterTitle,
        item.coverUrl,
        item.updatedAt.toUtc().toIso8601String(),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Download Queue Operations
  // ---------------------------------------------------------------------------

  Future<List<DownloadTask>> getDownloadTasks() async {
    final rows = await customSelect('SELECT * FROM download_queue ORDER BY updated_at DESC').get();
    return rows.map(_rowToDownloadTask).toList();
  }

  Future<void> upsertDownloadTask(DownloadTask task) async {
    await customStatement(
      '''
      INSERT INTO download_queue (
        id, canonical_id, source_id, series_title, chapter_url, chapter_title,
        chapter_number, status, downloaded_pages, total_pages, retry_count,
        local_dir, error_message, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        status = excluded.status,
        downloaded_pages = excluded.downloaded_pages,
        total_pages = excluded.total_pages,
        retry_count = excluded.retry_count,
        local_dir = excluded.local_dir,
        error_message = excluded.error_message,
        updated_at = excluded.updated_at
      ''',
      [
        task.id,
        task.canonicalId,
        task.sourceId,
        task.seriesTitle,
        task.chapterUrl,
        task.chapterTitle,
        task.chapterNumber,
        task.status.name,
        task.downloadedPages,
        task.totalPages,
        task.retryCount,
        task.localDir,
        task.errorMessage,
        task.updatedAt.toUtc().toIso8601String(),
      ],
    );
  }

  Future<void> deleteDownloadTask(String id) async {
    await customStatement('DELETE FROM download_queue WHERE id = ?', [id]);
  }

  // ---------------------------------------------------------------------------
  // Repositories & Installed Mangayomi Scripts
  // ---------------------------------------------------------------------------

  Future<List<RepositoryConfig>> getRepositories() async {
    final rows = await customSelect('SELECT * FROM extension_repos ORDER BY name ASC').get();
    return rows
        .map(
          (row) => RepositoryConfig(
            id: row.read<String>('id'),
            name: row.read<String>('name'),
            indexUrl: row.read<String>('index_url'),
            repoType: row.read<String>('repo_type'),
            enabled: row.read<int>('enabled') == 1,
            lastRefreshedAt: row.readNullable<String>('last_refreshed_at') != null
                ? DateTime.tryParse(row.read<String>('last_refreshed_at'))
                : null,
          ),
        )
        .toList();
  }

  Future<void> upsertRepository(RepositoryConfig repo) async {
    final existingByUrl = await customSelect(
      'SELECT id FROM extension_repos WHERE index_url = ?',
      variables: [Variable.withString(repo.indexUrl)],
    ).get();
    final targetId = existingByUrl.isNotEmpty ? existingByUrl.first.read<String>('id') : repo.id;

    await customStatement(
      '''
      INSERT INTO extension_repos (id, name, index_url, repo_type, enabled, last_refreshed_at)
      VALUES (?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        name = excluded.name,
        index_url = excluded.index_url,
        repo_type = excluded.repo_type,
        enabled = excluded.enabled,
        last_refreshed_at = excluded.last_refreshed_at
      ''',
      [
        targetId,
        repo.name,
        repo.indexUrl,
        repo.repoType,
        repo.enabled ? 1 : 0,
        repo.lastRefreshedAt?.toUtc().toIso8601String(),
      ],
    );
  }

  Future<void> deleteRepository(String id) async {
    await customStatement('DELETE FROM extension_repos WHERE id = ?', [id]);
  }

  Future<List<InstalledScriptExtension>> getInstalledScripts() async {
    final rows = await customSelect('SELECT * FROM installed_scripts ORDER BY name ASC').get();
    return rows
        .map(
          (row) => InstalledScriptExtension(
            id: row.read<String>('id'),
            name: row.read<String>('name'),
            lang: row.read<String>('lang'),
            engineType: row.read<String>('runtime_type'),
            version: row.read<String>('version'),
            baseUrl: row.read<String>('base_url'),
            sourceCode: row.read<String>('source_code'),
            iconUrl: row.readNullable<String>('icon_url'),
            enabled: row.read<int>('enabled') == 1,
          ),
        )
        .toList();
  }

  Future<void> upsertInstalledScript(InstalledScriptExtension ext) async {
    await customStatement(
      '''
      INSERT INTO installed_scripts (
        id, name, lang, runtime_type, version, base_url, source_code, icon_url, enabled
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        name = excluded.name,
        lang = excluded.lang,
        runtime_type = excluded.runtime_type,
        version = excluded.version,
        base_url = excluded.base_url,
        source_code = excluded.source_code,
        icon_url = excluded.icon_url,
        enabled = excluded.enabled
      ''',
      [
        ext.id,
        ext.name,
        ext.lang,
        ext.engineType,
        ext.version,
        ext.baseUrl,
        ext.sourceCode,
        ext.iconUrl,
        ext.enabled ? 1 : 0,
      ],
    );
  }

  Future<void> deleteInstalledScript(String id) async {
    await customStatement('DELETE FROM installed_scripts WHERE id = ?', [id]);
  }

  // ---------------------------------------------------------------------------
  // Canonical Series Index (Deduplicator & AniList Fallback Cache)
  // ---------------------------------------------------------------------------

  Future<void> upsertCanonicalIndex({
    required String canonicalId,
    required String normalizedTitle,
    required String displayTitle,
    required List<String> synonyms,
    required ContentFormat format,
    String? coverUrl,
    String? description,
    List<String> genres = const [],
  }) async {
    await customStatement(
      '''
      INSERT INTO canonical_series_index (
        canonical_id, normalized_title, display_title, synonyms_json,
        format, cover_url, description, genres_json, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(canonical_id) DO UPDATE SET
        display_title = excluded.display_title,
        synonyms_json = excluded.synonyms_json,
        format = excluded.format,
        cover_url = COALESCE(excluded.cover_url, canonical_series_index.cover_url),
        description = COALESCE(excluded.description, canonical_series_index.description),
        genres_json = excluded.genres_json,
        updated_at = excluded.updated_at
      ''',
      [
        canonicalId,
        normalizedTitle,
        displayTitle,
        jsonEncode(synonyms),
        format.key,
        coverUrl,
        description,
        jsonEncode(genres),
        DateTime.now().toUtc().toIso8601String(),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Row Mappers
  // ---------------------------------------------------------------------------

  LibraryEntry _rowToLibraryEntry(QueryRow row) => LibraryEntry(
        canonicalId: row.read<String>('canonical_id'),
        sourceId: row.read<String>('source_id'),
        seriesUrl: row.read<String>('series_url'),
        title: row.read<String>('title'),
        shelf: row.read<String>('shelf'),
        coverUrl: row.readNullable<String>('cover_url'),
        format: ContentFormatExt.fromString(row.read<String>('format')),
        isDownloaded: row.read<int>('is_downloaded') == 1,
        upscalerOverride: row.readNullable<String>('upscaler_override') != null
            ? UpscalerQualityExt.fromString(row.read<String>('upscaler_override'))
            : null,
        addedAt: DateTime.tryParse(row.read<String>('added_at')) ?? DateTime.now().toUtc(),
        updatedAt: DateTime.tryParse(row.read<String>('updated_at')) ?? DateTime.now().toUtc(),
      );

  HistoryItem _rowToHistoryItem(QueryRow row) => HistoryItem(
        canonicalId: row.read<String>('canonical_id'),
        sourceId: row.read<String>('source_id'),
        chapterUrl: row.read<String>('chapter_url'),
        chapterNumber: row.read<double>('chapter_number'),
        pageIndex: row.read<int>('page_index'),
        totalPages: row.read<int>('total_pages'),
        seriesTitle: row.read<String>('series_title'),
        seriesUrl: row.read<String>('series_url'),
        chapterTitle: row.read<String>('chapter_title'),
        coverUrl: row.readNullable<String>('cover_url'),
        updatedAt: DateTime.tryParse(row.read<String>('updated_at')) ?? DateTime.now().toUtc(),
      );

  DownloadTask _rowToDownloadTask(QueryRow row) => DownloadTask(
        id: row.read<String>('id'),
        canonicalId: row.read<String>('canonical_id'),
        sourceId: row.read<String>('source_id'),
        seriesTitle: row.read<String>('series_title'),
        chapterUrl: row.read<String>('chapter_url'),
        chapterTitle: row.read<String>('chapter_title'),
        chapterNumber: row.read<double>('chapter_number'),
        status: DownloadStatus.values.firstWhere(
          (e) => e.name == row.read<String>('status'),
          orElse: () => DownloadStatus.queued,
        ),
        downloadedPages: row.read<int>('downloaded_pages'),
        totalPages: row.read<int>('total_pages'),
        retryCount: row.read<int>('retry_count'),
        localDir: row.readNullable<String>('local_dir'),
        errorMessage: row.readNullable<String>('error_message'),
        updatedAt: DateTime.tryParse(row.read<String>('updated_at')) ?? DateTime.now().toUtc(),
      );
}
