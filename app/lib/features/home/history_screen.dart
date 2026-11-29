import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/database/models.dart';
import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';
import '../../core/theme/typography.dart';
import '../shared/komara_cover.dart';

/// Dedicated Chronological History Screen (`/history` — Section 4.2 B).
/// Sticky sections (`Today`, `Yesterday`, `This Week`, `Older`), search bar,
/// right-edge 1-tap Resume button, swipe-to-delete with Undo snackbar, and Clear All confirmation.
class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  String _query = '';

  String _bucketLabel(int epochMs) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs);
    final day = DateTime(dt.year, dt.month, dt.day);
    final diff = today.difference(day).inDays;
    if (diff <= 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    if (diff <= 7) return 'This Week';
    return 'Older';
  }

  Future<void> _confirmClearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Clear reading history?'),
        content: const Text('This removes all chronological history records from your device.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Clear All')),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(databaseProvider).clearAllHistory();
      ref.read(libraryRefreshTickProvider.notifier).state++;
    }
  }

  @override
  Widget build(BuildContext context) {
    final incognito = ref.watch(settingsProvider.select((s) => s.incognitoMode));
    final historyAsync = ref.watch(historyProvider(_query));
    final timeFmt = DateFormat('HH:mm · MMM d');

    return Scaffold(
      appBar: buildKomaraAppBar(
        context: context,
        incognito: incognito,
        title: const Text('History'),
        actions: [
          IconButton(
            tooltip: 'Clear All History',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: _confirmClearAll,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: SearchBar(
              hintText: 'Filter history by series or chapter...',
              leading: const Icon(Icons.search_rounded),
              onChanged: (val) => setState(() => _query = val),
            ),
          ),
          Expanded(
            child: historyAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Error loading history: $e')),
              data: (entries) {
                if (entries.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        incognito
                            ? 'Incognito Mode is active — reading activity is not recorded.'
                            : 'No reading history yet.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  );
                }

                final grouped = <String, List<ReadingHistoryEntry>>{};
                for (final e in entries) {
                  grouped.putIfAbsent(_bucketLabel(e.readAt), () => []).add(e);
                }

                final orderedKeys = ['Today', 'Yesterday', 'This Week', 'Older']
                    .where(grouped.containsKey)
                    .toList();

                return ListView(
                  children: [
                    for (final key in orderedKeys) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
                        child: Text(
                          key,
                          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                color: KomaraColors.primaryVermilion,
                              ),
                        ),
                      ),
                      for (final entry in grouped[key]!)
                        Dismissible(
                          key: ValueKey('hist_${entry.historyId}'),
                          direction: DismissDirection.endToStart,
                          background: Container(
                            color: KomaraColors.errorCrimson,
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.only(right: 20),
                            child: const Icon(Icons.delete_outline_rounded, color: Colors.white),
                          ),
                          onDismissed: (_) async {
                            await ref.read(databaseProvider).deleteHistoryEntry(entry.historyId);
                            ref.read(libraryRefreshTickProvider.notifier).state++;
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Removed ${entry.workTitle} from history'),
                                action: SnackBarAction(
                                  label: 'Undo',
                                  onPressed: () async {
                                    await ref.read(databaseProvider).recordReadingProgress(
                                          workKey: entry.workKey,
                                          unitId: entry.unitId,
                                          pageIndex: entry.lastPageRead,
                                          totalPages: entry.totalPages,
                                          markRead: false,
                                          incognito: false,
                                        );
                                    ref.read(libraryRefreshTickProvider.notifier).state++;
                                  },
                                ),
                              ),
                            );
                          },
                          child: ListTile(
                            leading: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: SizedBox(
                                width: 42,
                                height: 60,
                                child: KomaraCoverImage(
                                  coverUrl: entry.coverUrl,
                                  title: entry.workTitle,
                                ),
                              ),
                            ),
                            title: Text(entry.workTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(
                              'Ch. ${entry.unitNum == entry.unitNum.truncateToDouble() ? entry.unitNum.toInt() : entry.unitNum} · ${timeFmt.format(DateTime.fromMillisecondsSinceEpoch(entry.readAt))} · ${entry.sourceId}',
                              style: KomaraTypography.numericStyle(
                                Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                            trailing: IconButton.filledTonal(
                              tooltip: 'Resume',
                              icon: const Icon(Icons.play_arrow_rounded),
                              onPressed: () => context.push(
                                '/reader/${Uri.encodeComponent(entry.workKey)}/${Uri.encodeComponent(entry.unitId)}',
                              ),
                            ),
                            onTap: () => context.push('/work/${Uri.encodeComponent(entry.workKey)}'),
                          ),
                        ),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
