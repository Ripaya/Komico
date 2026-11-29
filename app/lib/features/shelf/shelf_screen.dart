import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/database/models.dart';
import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';
import '../shared/komara_components.dart';
import '../shared/komara_cover.dart';
import 'category_manager.dart';

/// Tab 2: Shelf — Library, Categories, Tags, Lists & Multi-Select (Section 4.2 C).
/// Optically balanced header: sliding `Local | Synced` bar cleanly separated from
/// category strip, smooth AnimatedSwitcher across Grid/List/Compact, and spring-animated batch dock.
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
    HapticFeedback.lightImpact();
    ref.read(libraryRefreshTickProvider.notifier).state++;
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Library checked (smart skip rules applied).')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final incognito = ref.watch(settingsProvider.select((s) => s.incognitoMode));
    final viewMode = ref.watch(settingsProvider.select((s) => s.shelfViewMode));
    final gridCols = ref.watch(settingsProvider.select((s) => s.shelfGridColumns));
    final worksAsync = ref.watch(shelfWorksProvider);
    final catsAsync = ref.watch(categoriesProvider);
    final updateErrors = ref.watch(updateErrorsProvider);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: buildKomaraAppBar(
        context: context,
        incognito: incognito,
        title: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: _searching
              ? TextField(
                  key: const ValueKey('shelf_search'),
                  autofocus: true,
                  decoration: const InputDecoration(
                    hintText: 'Filter shelf...',
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                  onChanged: (v) => setState(() => _searchQuery = v),
                )
              : Text(
                  _selectedWorkKeys.isNotEmpty
                      ? '${_selectedWorkKeys.length} selected'
                      : 'Shelf',
                  key: ValueKey('shelf_title_${_selectedWorkKeys.length}'),
                ),
        ),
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
      body: Stack(
        children: [
          Column(
            children: [
              // Clean geometric 2-row control rhythm: full-width sliding bar + scrollable category chips
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                child: KomaraSegmentedBar<bool>(
                  segments: const [
                    (false, 'Local Shelf'),
                    (true, 'Synced Lists'),
                  ],
                  selected: _syncedMode,
                  onChanged: (v) => setState(() {
                    _syncedMode = v;
                    _selectedCategory = 'all';
                  }),
                ),
              ),
              SizedBox(
                height: 38,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: const Text('All'),
                        selected: _selectedCategory == 'all',
                        onSelected: (_) {
                          HapticFeedback.selectionClick();
                          setState(() => _selectedCategory = 'all');
                        },
                      ),
                    ),
                    if (_syncedMode)
                      for (final st in const [
                        'Reading',
                        'Planning',
                        'Completed',
                        'Paused',
                        'Dropped',
                        'Repeating',
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(st),
                            selected: _selectedCategory == st,
                            onSelected: (_) {
                              HapticFeedback.selectionClick();
                              setState(() => _selectedCategory = st);
                            },
                          ),
                        )
                    else
                      for (final c in catsAsync.valueOrNull ?? const <CategoryRecord>[])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(c.name),
                            selected: _selectedCategory == c.categoryId,
                            onSelected: (_) {
                              HapticFeedback.selectionClick();
                              setState(() => _selectedCategory = c.categoryId);
                            },
                          ),
                        ),
                  ],
                ),
              ),
              const SizedBox(height: 8),

              // Quiet inline error strip (replaces heavy MaterialBanner)
              if (updateErrors.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => context.push('/update-errors'),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: KomaraColors.errorCrimson.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: KomaraColors.errorCrimson.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            size: 18,
                            color: KomaraColors.errorCrimson,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '${updateErrors.length} series failed to update',
                              style: Theme.of(context).textTheme.labelMedium,
                            ),
                          ),
                          Text(
                            'Recover',
                            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                  color: KomaraColors.errorCrimson,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              Expanded(
                child: worksAsync.when(
                  loading: () => const Center(child: CircularProgressIndicator(strokeWidth: 2.2)),
                  error: (e, _) => KomaraEmptyState(
                    icon: Icons.error_outline_rounded,
                    title: 'Unable to load shelf',
                    message: '$e',
                  ),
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
                      return KomaraEmptyState(
                        icon: Icons.collections_bookmark_outlined,
                        title: _searchQuery.isNotEmpty ? 'No matching titles' : 'Your Shelf is empty',
                        message: _searchQuery.isNotEmpty
                            ? 'Clear your filter or search for a different title.'
                            : 'Add series from Browse, index a Local Vault folder, or import a backup.',
                        actionLabel: _searchQuery.isNotEmpty ? null : 'Discover Series',
                        onAction: _searchQuery.isNotEmpty ? null : () => context.go('/browse'),
                      );
                    }

                    return RefreshIndicator(
                      onRefresh: _runSmartUpdate,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        child: switch (viewMode) {
                          ShelfViewMode.grid => GridView.builder(
                              key: ValueKey('grid_$gridCols'),
                              physics: const AlwaysScrollableScrollPhysics(
                                parent: BouncingScrollPhysics(),
                              ),
                              padding: const EdgeInsets.fromLTRB(16, 6, 16, 96),
                              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: gridCols.clamp(2, 4),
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
                          ShelfViewMode.list || ShelfViewMode.compact => ListView.separated(
                              key: ValueKey('list_${viewMode.name}'),
                              physics: const AlwaysScrollableScrollPhysics(
                                parent: BouncingScrollPhysics(),
                              ),
                              padding: const EdgeInsets.fromLTRB(0, 4, 0, 96),
                              itemCount: filtered.length,
                              separatorBuilder: (_, __) => const Divider(indent: 72, endIndent: 16),
                              itemBuilder: (context, idx) {
                                final w = filtered[idx];
                                final isCompact = viewMode == ShelfViewMode.compact;
                                final sel = _selectedWorkKeys.contains(w.workKey);
                                return ListTile(
                                  dense: isCompact,
                                  selected: sel,
                                  leading: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: SizedBox(
                                      width: isCompact ? 34 : 42,
                                      height: isCompact ? 48 : 58,
                                      child: KomaraCoverImage(
                                        coverUrl: w.coverUrl,
                                        title: w.displayTitle,
                                        medium: w.medium,
                                        memCacheWidth: 160,
                                      ),
                                    ),
                                  ),
                                  title: Text(
                                    w.displayTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text('${w.medium.label} · ${w.status}'),
                                  trailing: sel
                                      ? Icon(Icons.check_circle_rounded, color: scheme.primary)
                                      : null,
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
                      ),
                    );
                  },
                ),
              ),
            ],
          ),

          // Smoothly animated Fitts's Law thumb-zone floating multi-select dock
          Positioned(
            left: 16,
            right: 16,
            bottom: 14,
            child: AnimatedSlide(
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              offset: _selectedWorkKeys.isEmpty ? const Offset(0, 1.8) : Offset.zero,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 180),
                opacity: _selectedWorkKeys.isEmpty ? 0.0 : 1.0,
                child: IgnorePointer(
                  ignoring: _selectedWorkKeys.isEmpty,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: scheme.outlineVariant),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.28),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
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
            ),
          ),
        ],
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
                Text('Display & Sort', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 14),
                KomaraSegmentedBar<ShelfViewMode>(
                  segments: const [
                    (ShelfViewMode.grid, 'Grid'),
                    (ShelfViewMode.list, 'List'),
                    (ShelfViewMode.compact, 'Compact'),
                  ],
                  selected: settings.shelfViewMode,
                  onChanged: (m) => notifier.update((st) => st.copyWith(shelfViewMode: m)),
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  child: settings.shelfViewMode == ShelfViewMode.grid
                      ? Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Row(
                            children: [
                              const Text('Grid Columns'),
                              Expanded(
                                child: Slider(
                                  min: 2,
                                  max: 4,
                                  divisions: 2,
                                  label: '${settings.shelfGridColumns}',
                                  value: settings.shelfGridColumns.toDouble(),
                                  onChanged: (v) => notifier
                                      .update((st) => st.copyWith(shelfGridColumns: v.round())),
                                ),
                              ),
                              Text('${settings.shelfGridColumns}'),
                            ],
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                const SizedBox(height: 14),
                Text('Sort By', style: Theme.of(context).textTheme.labelMedium),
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
                const SizedBox(height: 14),
                Text('Medium', style: Theme.of(context).textTheme.labelMedium),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    FilterChip(
                      label: const Text('All'),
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
