import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/state/komara_providers.dart';

/// Source Migration Wizard (`/migrate/:workKey` — Section 4.1).
/// Rebinds a series to a new source while preserving read progress, bookmarks, and categories.
class MigrationWizardScreen extends ConsumerStatefulWidget {
  final String workKey;

  const MigrationWizardScreen({super.key, required this.workKey});

  @override
  ConsumerState<MigrationWizardScreen> createState() => _MigrationWizardScreenState();
}

class _MigrationWizardScreenState extends ConsumerState<MigrationWizardScreen> {
  String? _selectedSourceId;
  bool _preserveProgress = true;
  bool _preserveCategories = true;

  @override
  Widget build(BuildContext context) {
    final workAsync = ref.watch(workDetailProvider(widget.workKey));
    final sources = ref.watch(activeContentSourcesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Migrate Source')),
      body: workAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (work) {
          if (work == null) return const Center(child: Text('Series not found.'));
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: ListTile(
                  title: Text(work.displayTitle),
                  subtitle: Text('Current source: ${work.sourceId}'),
                ),
              ),
              const SizedBox(height: 16),
              CheckboxListTile(
                value: _preserveProgress,
                onChanged: (v) => setState(() => _preserveProgress = v ?? true),
                title: const Text('Preserve Read Chapters & Bookmarks'),
              ),
              CheckboxListTile(
                value: _preserveCategories,
                onChanged: (v) => setState(() => _preserveCategories = v ?? true),
                title: const Text('Preserve Shelf Categories & Tags'),
              ),
              const SizedBox(height: 16),
              Text('Select Target Source', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              ...sources.map(
                (src) => Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: Icon(
                      _selectedSourceId == src.id
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                    ),
                    title: Text(src.name),
                    subtitle: Text(src.origin.badgeLabel),
                    onTap: () => setState(() => _selectedSourceId = src.id),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _selectedSourceId == null
                    ? null
                    : () async {
                        await ref.read(databaseProvider).upsertWork(
                              work.copyWith(sourceId: _selectedSourceId!),
                            );
                        ref.read(libraryRefreshTickProvider.notifier).state++;
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Migrated ${work.displayTitle} to $_selectedSourceId')),
                        );
                        context.pop();
                      },
                icon: const Icon(Icons.swap_horiz_rounded),
                label: const Text('Complete Migration'),
              ),
            ],
          );
        },
      ),
    );
  }
}
