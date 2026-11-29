import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/database/models.dart';
import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';
import '../../core/theme/typography.dart';
import '../shared/komara_components.dart';
import '../shared/komara_cover.dart';

/// Dedicated Chronological History Screen (`/history` — Section 4.2 B).
/// Grouped chronological buckets (`Today`, `Yesterday`, `This Week`, `Older`),
/// unified search field, 1-tap Resume button, swipe-to-delete with Undo, and Clear All confirmation.
class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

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
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: KomaraSearchField(
              controller: _searchCtrl,
              hintText: 'Filter history by series or chapter...',
              onChanged: (val) => setState(() => _query = val),
              trailing: _query.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _query = '');
                      },
                    )
                  : null,
            ),
          ),
          Expanded(
            child: historyAsync.when(
              loading: () => const Center(child: CircularProgressIndicator(strokeWidth: 2.2)),
              error: (e, _) => KomaraEmptyState(
                icon: Icons.error_outline_rounded,
                title: 'Unable to load history',
                message: '$e',
              ),
              data: (entries) {
                if (entries.isEmpty) {
                  return KomaraEmptyState(
                    icon: incognito ? Icons.visibility_off_outlined : Icons.history_rounded,
                    title: incognito ? 'Incognito is active' : 'No reading history yet',
                    message: incognito
                        ? 'Your reading activity is paused and never recorded while Incognito is on.'
                        : 'Chapters you read will appear here organized chronologically.',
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
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.only(bottom: 28),
                  children: [
                    for (final key in orderedKeys) ...[
                      KomaraGroupLabel(key),
                      KomaraGroupedSection(
                        dividerIndent: 74,
                        children: grouped[key]!.map((entry) {
                          final ch = entry.unitNum == entry.unitNum.truncateToDouble()
                              ? entry.unitNum.toInt()
                              : entry.unitNum;
                          return Dismissible(
                            key: ValueKey('hist_${entry.historyId}'),
                            direction: DismissDirection.endToStart,
                            background: Container(
                              color: KomaraColors.errorCrimson,
                              alignment: Alignment.centerRight,
                              padding: const EdgeInsets.only(right: 20),
                              child: const Icon(Icons.delete_outline_rounded, color: Colors.white),
                            ),
                            onDismissed: (_) async {
                              HapticFeedback.lightImpact();
                              await ref.read(databaseProvider).deleteHistoryEntry(entry.historyId);
                              ref.read(libraryRefreshTickProvider.notifier).state++;
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Removed ${entry.workTitle}'),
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
                                  width: 40,
                                  height: 56,
                                  child: KomaraCoverImage(
                                    coverUrl: entry.coverUrl,
                                    title: entry.workTitle,
                                    memCacheWidth: 160,
                                  ),
                                ),
                              ),
                              title: Text(
                                entry.workTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                'Ch. $ch · ${timeFmt.format(DateTime.fromMillisecondsSinceEpoch(entry.readAt))}',
                                style: KomaraTypography.numericStyle(
                                  Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                              trailing: IconButton.filledTonal(
                                tooltip: 'Resume',
                                icon: const Icon(Icons.play_arrow_rounded, size: 20),
                                onPressed: () => context.push(
                                  '/reader/${Uri.encodeComponent(entry.workKey)}/${Uri.encodeComponent(entry.unitId)}',
                                ),
                              ),
                              onTap: () =>
                                  context.push('/work/${Uri.encodeComponent(entry.workKey)}'),
                            ),
                          );
                        }).toList(),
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
