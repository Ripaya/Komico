import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/models.dart';
import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';
import '../../core/theme/typography.dart';
import 'download_worker.dart';

/// Persistent Background Download Queue Screen (`/downloads` — Section 6.2).
/// Supports Pause, Resume, Cancel, and Drag-to-Reorder.
class DownloadQueueScreen extends ConsumerWidget {
  const DownloadQueueScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasksAsync = ref.watch(downloadTasksProvider);
    final settings = ref.watch(settingsProvider);
    final controller = DownloadQueueController(
      db: ref.read(databaseProvider),
      dio: ref.read(httpClientProvider).dio,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Download Queue'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: Card(
              child: ListTile(
                leading: const Icon(Icons.bolt_rounded, color: KomaraColors.primaryVermilion),
                title: Text(
                  '${settings.concurrentPages} concurrent pages · Download Ahead: ${settings.downloadAheadCount}',
                  style: KomaraTypography.numericStyle(Theme.of(context).textTheme.titleSmall),
                ),
                subtitle: Text(
                  '${settings.wifiOnlyDownloads ? 'Wi-Fi Only' : 'Wi-Fi + Cellular'} · ${settings.downloadAsCbz ? 'CBZ Archive' : 'Raw Folder'}',
                ),
              ),
            ),
          ),
          Expanded(
            child: tasksAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Error: $e')),
              data: (tasks) {
                if (tasks.isEmpty) {
                  return const Center(
                    child: Text('Download queue is empty.'),
                  );
                }
                return ReorderableListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  itemCount: tasks.length,
                  onReorder: (oldIndex, newIndex) async {
                    final list = [...tasks];
                    if (newIndex > oldIndex) newIndex--;
                    final moved = list.removeAt(oldIndex);
                    list.insert(newIndex, moved);
                    await controller.reorderQueue(list);
                    ref.read(libraryRefreshTickProvider.notifier).state++;
                  },
                  itemBuilder: (context, idx) {
                    final task = tasks[idx];
                    final isPaused = task.status == DownloadStatus.paused;
                    return Card(
                      key: ValueKey(task.taskId),
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        leading: const Icon(Icons.drag_handle_rounded),
                        title: Text(task.unitId, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 4),
                            LinearProgressIndicator(
                              value: task.progress,
                              color: KomaraColors.primaryVermilion,
                            ),
                            const SizedBox(height: 4),
                            Text('${task.status.name.toUpperCase()} · ${(task.progress * 100).round()}%'),
                          ],
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: isPaused ? 'Resume' : 'Pause',
                              icon: Icon(isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded),
                              onPressed: () async {
                                if (isPaused) {
                                  await controller.resumeTask(task.taskId);
                                } else {
                                  await controller.pauseTask(task.taskId);
                                }
                                ref.read(libraryRefreshTickProvider.notifier).state++;
                              },
                            ),
                            IconButton(
                              tooltip: 'Cancel',
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () async {
                                await controller.cancelTask(task.taskId);
                                ref.read(libraryRefreshTickProvider.notifier).state++;
                              },
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
