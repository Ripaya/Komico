import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/models.dart';
import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';
import '../../core/theme/typography.dart';
import 'chapter_comments_sheet.dart';

/// Checkpoint-Locked Buddy-Read Clubs Screen (`/clubs` — Section 10, Phase 5.1).
class ClubsScreen extends ConsumerWidget {
  const ClubsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final clubs = ref.watch(buddyClubsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Buddy-Read Clubs')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _createClubDialog(context, ref),
        icon: const Icon(Icons.group_add_outlined),
        label: const Text('Start Club'),
      ),
      body: clubs.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Create a checkpoint-locked Buddy-Read Club. Discussions stay spoiler-sealed until you log up to the weekly chapter checkpoint.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: clubs.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, idx) {
                final club = clubs[idx];
                return Card(
                  child: ListTile(
                    leading: Icon(
                      club.isPrivate ? Icons.lock_outline_rounded : Icons.groups_rounded,
                      color: KomaraColors.primaryVermilion,
                    ),
                    title: Text(club.name),
                    subtitle: Text(
                      '${club.workTitle} · Checkpoint Ch. ${club.checkpointUnit.toInt()} · ${club.memberCount} readers',
                      style: KomaraTypography.numericStyle(Theme.of(context).textTheme.bodySmall),
                    ),
                    trailing: FilledButton.tonal(
                      onPressed: () => showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        builder: (_) => ChapterCommentsSheet(
                          workKey: club.workKey,
                          unitNum: club.checkpointUnit,
                          workTitle: club.name,
                        ),
                      ),
                      child: const Text('Thread'),
                    ),
                  ),
                );
              },
            ),
    );
  }

  Future<void> _createClubDialog(BuildContext context, WidgetRef ref) async {
    final nameCtrl = TextEditingController();
    final workCtrl = TextEditingController();
    final cpCtrl = TextEditingController(text: '10');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Buddy-Read Club'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Club Name')),
            TextField(controller: workCtrl, decoration: const InputDecoration(labelText: 'Series Title')),
            TextField(
              controller: cpCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Weekly Checkpoint Chapter #'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Create')),
        ],
      ),
    );
    if (ok != true) return;
    final cp = double.tryParse(cpCtrl.text.trim()) ?? 10.0;
    final club = BuddyClub(
      clubId: 'club_${DateTime.now().millisecondsSinceEpoch}',
      name: nameCtrl.text.trim().isEmpty ? 'Weekend Panel Club' : nameCtrl.text.trim(),
      workKey: 'club_work_${DateTime.now().millisecondsSinceEpoch}',
      workTitle: workCtrl.text.trim().isEmpty ? 'Selected Series' : workCtrl.text.trim(),
      checkpointUnit: cp,
      memberCount: 1,
    );
    ref.read(buddyClubsProvider.notifier).state = [club, ...ref.read(buddyClubsProvider)];
  }
}
