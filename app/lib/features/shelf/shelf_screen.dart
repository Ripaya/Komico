import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/database/models.dart';
import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';
import '../shared/komara_cover.dart';
import 'category_manager.dart';

/// Tab 2: Shelf — Library, Categories, Tags, Lists & Multi-Select (Section 4.2 C).
class ShelfScreen extends ConsumerStatefulWidget {
  const ShelfScreen({super.key});

  @override
  ConsumerState<ShelfScreen> createState() => _ShelfScreenState();
}

class _ShelfScreenState extends ConsumerState<ShelfScreen> {
  String _selectedCategory = 'all';
  bool _syncedMode = false; // Local | Synced
  String _searchQuery = '';
  bool _searching = false;
  String _sortBy = 'updated'; // updated, title, score
  WorkMedium? _mediumFilter;
  final Set<String> _selectedWorkKeys = {};

  void _toggleSelection(String workKey) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_selectedWorkKeys.contains(workKey)) {
        _selectedWorkKeys.remove(workKey);
      } else {
        _selectedWorkKeys.add(workKey);
      }
    });
  }

  Future<void> _runSmartUpdate() async {
    ref.read(libraryRefreshTickProvider.notifier).state++;
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Library checked (smart skip rules applied).')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final worksAsync = ref.watch(shelfWorksProvider);
    final catsAsync = ref.watch(categoriesProvider);
    final updateErrors = ref.watch(updateErrorsProvider);

    return Scaffold(
      appBar: buildKomaraAppBar(
        context: context,
        incognito: settings.incognitoMode,
        title: _searching
            ? TextField(
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Filter shelf...',
                  border: InputBorder.none,
                ),
                onChanged: (v) => setState(() => _searchQuery = v),
              )
            : Text(_selectedWorkKeys.isNotEmpty
                ? '${_selectedWorkKeys.length} selected'
                : 'Shelf'),
        actions: [
          if (_selectedWorkKeys.isNotEmpty)
            IconButton(
              tooltip: 'Clear selection',
              icon: const Icon(Icons.close_rounded),
              onPressed: () => setState(() => _selectedWorkKeys.clear()),
            )
          else ...[
            IconButton(
              tooltip: 'Search Shelf',
              icon: Icon(_searching ? Icons.close_rounded : Icons.search_rounded),
              onPressed: () => setState(() {
                _searching = !_searching;
                if (!_searching) _searchQuery = '';
              }),
            ),
            IconButton(
              tooltip: 'Filter & Sort',
              icon: const Icon(Icons.tune_rounded),
              onPressed: () => _openFilterSortSheet(context),
            ),
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'categories') {
                  showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => const CategoryManagerSheet(),
                  );
                } else if (v == 'downloads') {
                  context.push('/downloads');
                } else if (v == 'errors') {
                  context.push('/update-errors');
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'categories', child: Text('Manage Categories & Hidden Vaults')),
                PopupMenuItem(value: 'downloads', child: Text('Download Queue')),
                PopupMenuItem(value: 'errors', child: Text('Update Errors')),
              ],
            ),
          ],
        ],
      ),
      body: Column(
        children: [
          // Top controls: Local | Synced + scrollable Category/Tracker pills
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
            child: Row(
              children: [
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Local')),
                    ButtonSegment(value: true, label: Text('Synced')),
                  ],
                  selected: {_syncedMode},
                  onSelectionChanged: (s) => setState(() => _syncedMode = s.first),
                  showSelectedIcon: false,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: const Text('All'),
                            selected: _selectedCategory == 'all',
                            onSelected: (_) => setState(() => _selectedCategory = 'all'),
                          ),
                        ),
                        if (_syncedMode)
                          for (final st in const ['Reading', 'Planning', 'Completed', 'Paused', 'Dropped', 'Repeating'])
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(st),
                                selected: _selectedCategory == st,
                                onSelected: (_) => setState(() => _selectedCategory = st),
                              ),
                            )
                        else
                          for (final c in catsAsync.valueOrNull ?? const <CategoryRecord>[])
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(c.name),
                                selected: _selectedCategory == c.categoryId,
                                onSelected: (_) => setState(() => _selectedCategory = c.categoryId),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          if (updateErrors.isNotEmpty)
            MaterialBanner(
              content: Text('${updateErrors.length} series failed to update.'),
              backgroundColor: KomaraColors.errorCrimson.withValues(alpha: 0.14),
              actions: [
                TextButton(
                  onPressed: () => context.push('/update-errors'),
                  child: const Text('Recover'),
                ),
              ],
            ),

          Expanded(
            child: worksAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Error: $e')),
              data: (works) {
                final filtered = works.where((w) {
                  if (_searchQuery.isNotEmpty &&
                      !w.displayTitle.toLowerCase().contains(_searchQuery.toLowerCase())) {
                    return false;
                  }
                  if (_mediumFilter != null && w.medium != _mediumFilter) return false;
                  if (_syncedMode &&
                      _selectedCategory != 'all' &&
                      (w.trackerStatus ?? 'Reading') != _selectedCategory) {
                    return false;
                  }
                  return true;
                }).toList();

                if (_sortBy == 'title') {
                  filtered.sort((a, b) => a.displayTitle.compareTo(b.displayTitle));
                } else if (_sortBy == 'score') {
                  filtered.sort((a, b) => (b.personalScore ?? 0).compareTo(a.personalScore ?? 0));
                } else {
                  filtered.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
                }

                if (filtered.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.collections_bookmark_outlined, size: 48),
                          const SizedBox(height: 12),
                          Text('Your Shelf is empty', style: Theme.of(context).textTheme.titleLarge),
                          const SizedBox(height: 6),
                          const Text('Add series from Browse, Local Vault, or import your backup.'),
                          const SizedBox(height: 14),
                          FilledButton(
                            onPressed: () => context.go('/browse'),
                            child: const Text('Discover Series'),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return RefreshIndicator(
                  onRefresh: _runSmartUpdate,
                  child: switch (settings.shelfViewMode) {
                    ShelfViewMode.grid => GridView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: settings.shelfGridColumns.clamp(2, 4),
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 12,
                          childAspectRatio: 0.56,
                        ),
                        itemCount: filtered.length,
                        itemBuilder: (context, idx) {
                          final w = filtered[idx];
                          return KomaraCoverCard(
                            work: w,
                            selected: _selectedWorkKeys.contains(w.workKey),
                            onTap: () {
                              if (_selectedWorkKeys.isNotEmpty) {
                                _toggleSelection(w.workKey);
                              } else {
                                context.push('/work/${Uri.encodeComponent(w.workKey)}');
                              }
                            },
                            onLongPress: () => _toggleSelection(w.workKey),
                          );
                        },
                      ),
                    ShelfViewMode.list || ShelfViewMode.compact => ListView.builder(
                        padding: const EdgeInsets.only(bottom: 96),
                        itemCount: filtered.length,
                        itemBuilder: (context, idx) {
                          final w = filtered[idx];
                          final isCompact = settings.shelfViewMode == ShelfViewMode.compact;
                          final sel = _selectedWorkKeys.contains(w.workKey);
                          return ListTile(
                            dense: isCompact,
                            selected: sel,
                            leading: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: SizedBox(
                                width: isCompact ? 34 : 44,
                                height: isCompact ? 48 : 62,
                                child: KomaraCoverImage(
                                  coverUrl: w.coverUrl,
                                  title: w.displayTitle,
                                  medium: w.medium,
                                ),
                              ),
                            ),
                            title: Text(w.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text('${w.medium.label} · ${w.status}'),
                            trailing: sel ? const Icon(Icons.check_circle_rounded) : null,
                            onTap: () {
                              if (_selectedWorkKeys.isNotEmpty) {
                                _toggleSelection(w.workKey);
                              } else {
                                context.push('/work/${Uri.encodeComponent(w.workKey)}');
                              }
                            },
                            onLongPress: () => _toggleSelection(w.workKey),
                          );
                        },
                      ),
                  },
                );
              },
            ),
          ),
        ],
      ),

      // Fitts's Law thumb-zone multi-select batch toolbar
      bottomSheet: _selectedWorkKeys.isEmpty
          ? null
          : Material(
              elevation: 8,
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      IconButton(
                        tooltip: 'Categories',
                        icon: const Icon(Icons.label_outline_rounded),
                        onPressed: () => showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          builder: (_) => const CategoryManagerSheet(),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Mark Read',
                        icon: const Icon(Icons.done_all_rounded),
                        onPressed: () async {
                          final db = ref.read(databaseProvider);
                          for (final wk in _selectedWorkKeys) {
                            final units = await db.getUnitsForWork(wk);
                            await db.setUnitsRead(units.map((u) => u.unitId).toList(), true);
                          }
                          setState(() => _selectedWorkKeys.clear());
                          ref.read(libraryRefreshTickProvider.notifier).state++;
                        },
                      ),
                      IconButton(
                        tooltip: 'Migrate',
                        icon: const Icon(Icons.swap_horiz_rounded),
                        onPressed: () {
                          final first = _selectedWorkKeys.first;
                          setState(() => _selectedWorkKeys.clear());
                          context.push('/migrate/${Uri.encodeComponent(first)}');
                        },
                      ),
                      IconButton(
                        tooltip: 'Remove from Shelf',
                        icon: const Icon(Icons.delete_outline_rounded, color: KomaraColors.errorCrimson),
                        onPressed: () async {
                          final db = ref.read(databaseProvider);
                          for (final wk in _selectedWorkKeys) {
                            final w = await db.getWork(wk);
                            if (w != null) {
                              await db.upsertWork(w.copyWith(inShelf: false));
                            }
                          }
                          setState(() => _selectedWorkKeys.clear());
                          ref.read(libraryRefreshTickProvider.notifier).state++;
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  void _openFilterSortSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => Consumer(
        builder: (ctx, ref, _) {
          final settings = ref.watch(settingsProvider);
          final notifier = ref.read(settingsProvider.notifier);
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Shelf View & Sort', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                SegmentedButton<ShelfViewMode>(
                  segments: const [
                    ButtonSegment(value: ShelfViewMode.grid, label: Text('Grid'), icon: Icon(Icons.grid_view_rounded)),
                    ButtonSegment(value: ShelfViewMode.list, label: Text('List'), icon: Icon(Icons.view_list_rounded)),
                    ButtonSegment(value: ShelfViewMode.compact, label: Text('Compact'), icon: Icon(Icons.density_small_rounded)),
                  ],
                  selected: {settings.shelfViewMode},
                  onSelectionChanged: (s) => notifier.update((st) => st.copyWith(shelfViewMode: s.first)),
                ),
                if (settings.shelfViewMode == ShelfViewMode.grid) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Text('Columns'),
                      Expanded(
                        child: Slider(
                          min: 2,
                          max: 4,
                          divisions: 2,
                          label: '${settings.shelfGridColumns}',
                          value: settings.shelfGridColumns.toDouble(),
                          onChanged: (v) =>
                              notifier.update((st) => st.copyWith(shelfGridColumns: v.round())),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Recently Updated'),
                      selected: _sortBy == 'updated',
                      onSelected: (_) => setState(() => _sortBy = 'updated'),
                    ),
                    ChoiceChip(
                      label: const Text('Alphabetical'),
                      selected: _sortBy == 'title',
                      onSelected: (_) => setState(() => _sortBy = 'title'),
                    ),
                    ChoiceChip(
                      label: const Text('Score'),
                      selected: _sortBy == 'score',
                      onSelected: (_) => setState(() => _sortBy = 'score'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    FilterChip(
                      label: const Text('All Mediums'),
                      selected: _mediumFilter == null,
                      onSelected: (_) => setState(() => _mediumFilter = null),
                    ),
                    for (final m in WorkMedium.values)
                      FilterChip(
                        label: Text(m.label),
                        selected: _mediumFilter == m,
                        onSelected: (_) => setState(() => _mediumFilter = m),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
