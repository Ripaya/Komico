import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:workmanager/workmanager.dart';

import '../../core/database/komara_db.dart';
import '../../core/database/models.dart';
import '../../core/extensions/content_source.dart';

const String kKomaraDownloadTaskName = 'komara_background_download';
const String kKomaraLibraryUpdateTaskName = 'komara_library_update';

@pragma('vm:entry-point')
void komaraWorkmanagerDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    return true;
  });
}

/// Offline Download Queue & Download Ahead engine (Section 6.2).
/// - Persists tasks to Drift `download_tasks`.
/// - Disambiguates duplicate chapter names via deterministic SHA-1 suffix.
/// - Supports concurrent page downloads (default 5), Pause/Resume/Cancel/Reorder,
///   CBZ archive or raw image folder output, and automatic `.nomedia` creation.
class DownloadQueueController {
  final KomaraDatabase db;
  final Dio dio;
  final Set<String> _pausedTaskIds = {};
  final Set<String> _cancelledTaskIds = {};

  DownloadQueueController({required this.db, required this.dio});

  /// Generates a collision-free filename even when two chapters share a title.
  static String safeDisambiguatedFilename({
    required String unitId,
    required String chapterTitle,
    required bool asCbz,
  }) {
    final clean = chapterTitle
        .replaceAll(RegExp(r'[^a-zA-Z0-9._ -]'), '_')
        .trim()
        .replaceAll(RegExp(r'\s+'), '_');
    final hash = sha1.convert(utf8.encode(unitId)).toString().substring(0, 8);
    final base = clean.isEmpty ? 'chapter' : clean;
    return asCbz ? '${base}_$hash.cbz' : '${base}_$hash';
  }

  Future<DownloadTaskRecord> enqueueUnit({
    required WorkRecord work,
    required UnitRecord unit,
  }) async {
    final existing = await db.getDownloadTasks();
    final taskId = 'dl_${unit.unitId}';
    final task = DownloadTaskRecord(
      taskId: taskId,
      workKey: work.workKey,
      unitId: unit.unitId,
      status: DownloadStatus.queued,
      progress: 0.0,
      queueOrder: existing.length,
    );
    await db.upsertDownloadTask(task);
    return task;
  }

  /// Download Ahead: automatically queues the next [count] unread chapters while reading.
  Future<List<DownloadTaskRecord>> enqueueDownloadAhead({
    required WorkRecord work,
    required UnitRecord currentUnit,
    required int count,
  }) async {
    if (count <= 0) return const [];
    final allUnits = await db.getUnitsForWork(work.workKey, ascending: true);
    final idx = allUnits.indexWhere((u) => u.unitId == currentUnit.unitId);
    if (idx < 0) return const [];

    final queued = <DownloadTaskRecord>[];
    for (int i = idx + 1; i < allUnits.length && queued.length < count; i++) {
      final candidate = allUnits[i];
      if (!candidate.isRead && !candidate.isDownloaded) {
        queued.add(await enqueueUnit(work: work, unit: candidate));
      }
    }
    return queued;
  }

  Future<void> pauseTask(String taskId) async {
    _pausedTaskIds.add(taskId);
    final tasks = await db.getDownloadTasks();
    for (final t in tasks.where((e) => e.taskId == taskId)) {
      await db.upsertDownloadTask(
        DownloadTaskRecord(
          taskId: t.taskId,
          workKey: t.workKey,
          unitId: t.unitId,
          status: DownloadStatus.paused,
          progress: t.progress,
          queueOrder: t.queueOrder,
        ),
      );
    }
  }

  Future<void> resumeTask(String taskId) async {
    _pausedTaskIds.remove(taskId);
    final tasks = await db.getDownloadTasks();
    for (final t in tasks.where((e) => e.taskId == taskId)) {
      await db.upsertDownloadTask(
        DownloadTaskRecord(
          taskId: t.taskId,
          workKey: t.workKey,
          unitId: t.unitId,
          status: DownloadStatus.queued,
          progress: t.progress,
          queueOrder: t.queueOrder,
        ),
      );
    }
  }

  Future<void> cancelTask(String taskId) async {
    _cancelledTaskIds.add(taskId);
    await db.deleteDownloadTask(taskId);
  }

  Future<void> reorderQueue(List<DownloadTaskRecord> reordered) async {
    for (int i = 0; i < reordered.length; i++) {
      final t = reordered[i];
      await db.upsertDownloadTask(
        DownloadTaskRecord(
          taskId: t.taskId,
          workKey: t.workKey,
          unitId: t.unitId,
          status: t.status,
          progress: t.progress,
          queueOrder: i,
          errorMsg: t.errorMsg,
        ),
      );
    }
  }

  /// Executes a single download task with bounded page concurrency (default 5)
  /// and saves either a `.cbz` archive or raw image folder with `.nomedia`.
  Future<String?> runTask({
    required DownloadTaskRecord task,
    required UnitRecord unit,
    required ContentSource source,
    int concurrentPages = 5,
    bool saveAsCbz = true,
  }) async {
    _cancelledTaskIds.remove(task.taskId);
    try {
      await db.upsertDownloadTask(
        DownloadTaskRecord(
          taskId: task.taskId,
          workKey: task.workKey,
          unitId: task.unitId,
          status: DownloadStatus.downloading,
          progress: 0.05,
          queueOrder: task.queueOrder,
        ),
      );

      final pages = await source.getPageList(unit.url);
      if (pages.isEmpty) {
        throw StateError('No pages returned for ${unit.title}');
      }

      final baseDir = await getApplicationSupportDirectory();
      final downloadsRoot = Directory(p.join(baseDir.path, 'KomaraDownloads', task.workKey));
      if (!await downloadsRoot.exists()) {
        await downloadsRoot.create(recursive: true);
      }
      final nomedia = File(p.join(downloadsRoot.path, '.nomedia'));
      if (!await nomedia.exists()) await nomedia.create();

      final downloadedPages = List<List<int>?>.filled(pages.length, null);
      var completed = 0;
      final batchSize = concurrentPages.clamp(1, 8);

      for (int offset = 0; offset < pages.length; offset += batchSize) {
        if (_cancelledTaskIds.contains(task.taskId) || _pausedTaskIds.contains(task.taskId)) {
          return null;
        }
        final batch = pages.skip(offset).take(batchSize).toList();
        await Future.wait(
          batch.map((page) async {
            if (page.memoryBytes != null) {
              downloadedPages[page.index] = page.memoryBytes!;
            } else if (page.localFilePath != null) {
              downloadedPages[page.index] = await File(page.localFilePath!).readAsBytes();
            } else if (page.imageUrl != null) {
              final res = await dio.get<List<int>>(
                page.imageUrl!,
                options: Options(
                  responseType: ResponseType.bytes,
                  headers: {
                    ...source.getImageHeaders(page.imageUrl!),
                    ...page.headers,
                  },
                ),
              );
              downloadedPages[page.index] = res.data ?? const <int>[];
            }
            completed++;
            await db.upsertDownloadTask(
              DownloadTaskRecord(
                taskId: task.taskId,
                workKey: task.workKey,
                unitId: task.unitId,
                status: DownloadStatus.downloading,
                progress: (completed / pages.length).clamp(0.05, 0.95),
                queueOrder: task.queueOrder,
              ),
            );
          }),
        );
      }

      final targetName = safeDisambiguatedFilename(
        unitId: unit.unitId,
        chapterTitle: unit.title,
        asCbz: saveAsCbz,
      );
      final targetPath = p.join(downloadsRoot.path, targetName);

      if (saveAsCbz) {
        final archive = Archive();
        for (int i = 0; i < downloadedPages.length; i++) {
          final bytes = downloadedPages[i];
          if (bytes == null) continue;
          final fileName = '${(i + 1).toString().padLeft(4, '0')}.jpg';
          archive.addFile(ArchiveFile(fileName, bytes.length, bytes));
        }
        final zipData = ZipEncoder().encode(archive);
        await File(targetPath).writeAsBytes(zipData);
      } else {
        final chapterDir = Directory(targetPath);
        await chapterDir.create(recursive: true);
        for (int i = 0; i < downloadedPages.length; i++) {
          final bytes = downloadedPages[i];
          if (bytes == null) continue;
          final fileName = '${(i + 1).toString().padLeft(4, '0')}.jpg';
          await File(p.join(chapterDir.path, fileName)).writeAsBytes(bytes);
        }
      }

      await db.markUnitDownloaded(unit.unitId, true, localPath: targetPath);
      await db.upsertDownloadTask(
        DownloadTaskRecord(
          taskId: task.taskId,
          workKey: task.workKey,
          unitId: task.unitId,
          status: DownloadStatus.completed,
          progress: 1.0,
          queueOrder: task.queueOrder,
        ),
      );
      return targetPath;
    } catch (e) {
      await db.upsertDownloadTask(
        DownloadTaskRecord(
          taskId: task.taskId,
          workKey: task.workKey,
          unitId: task.unitId,
          status: DownloadStatus.failed,
          progress: task.progress,
          queueOrder: task.queueOrder,
          errorMsg: e.toString(),
        ),
      );
      return null;
    }
  }
}
