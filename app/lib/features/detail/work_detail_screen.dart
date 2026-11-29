import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/database/models.dart';
import '../../core/legal_sources/authenticated_web_source.dart';
import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';
import '../../core/theme/typography.dart';
import '../downloads/download_worker.dart';
import '../shared/komara_cover.dart';
import '../social/chapter_comments_sheet.dart';

/// Series Detail Screen (`/work/:workKey` — Section 4.2 E).
/// - Hero cover transition + blurred backdrop
/// - Segmented switch (`Tracker Metadata` | `Source Metadata`) + Custom Metadata Edit
/// - Quick Action Row (Shelf, Tracker Status, Official Where to Read, WebView, Migrate)
/// - 2-segment content switch: `Chapters` | `Discussion`
/// - Missing Chapter Gap dividers + Multi-select batch toolbar
/// - Auto-hiding pill `"Resume Ch. X"` FAB in lower-right thumb zone (Fitts's Law)
class WorkDetailScreen extends ConsumerStatefulWidget {
  final String workKey;

  const WorkDetailScreen({super.key, required this.workKey});

  @override
  ConsumerState<WorkDetailScreen> createState() => _WorkDetailScreenState();
}

class _WorkDetailScreenState extends ConsumerState<WorkDetailScreen> {
  final ScrollController _scrollCtrl = ScrollController();
  bool _fabVisible = true;
  bool _showDiscussion = false;
  bool _ascending = false;
  String _chapterFilter = 'all'; // all, unread, downloaded, bookmarked
  final Set<String> _selectedUnitIds = {};
  FourAxisRating _fourAxis = const FourAxisRating();

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(() {
      final dir = _scrollCtrl.position.userScrollDirection;
      if (dir == ScrollDirection.reverse && _fabVisible) {
        setState(() => _fabVisible = false);
      } else if (dir == ScrollDirection.forward && !_fabVisible) {
        setState(() => _fabVisible = true);
      }
    });
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final workAsync = ref.watch(workDetailProvider(widget.workKey));
    final unitsAsync = ref.watch(workUnitsProvider(widget.workKey));

    return workAsync.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(body: Center(child: Text('Error: $e'))),
      data: (work) {
        if (work == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Not Found')),
            body: const Center(child: Text('Series not found in local database.')),
          );
        }

        final units = unitsAsync.valueOrNull ?? const <UnitRecord>[];
        final sortedUnits = [...units]..sort((a, b) =>
            _ascending ? a.unitNum.compareTo(b.unitNum) : b.unitNum.compareTo(a.unitNum));

        final filteredUnits = sortedUnits.where((u) {
          if (_chapterFilter == 'unread' && u.isRead) return false;
          if (_chapterFilter == 'downloaded' && !u.isDownloaded) return false;
          if (_chapterFilter == 'bookmarked' && !u.isBookmarked) return false;
          return true;
        }).toList();

        // Next unread unit for Resume FAB
        final ascUnits = [...units]..sort((a, b) => a.unitNum.compareTo(b.unitNum));
        final resumeUnit = ascUnits.where((u) => !u.isRead).firstOrNull ?? ascUnits.lastOrNull;

        return Scaffold(
          appBar: buildKomaraAppBar(
            context: context,
            incognito: settings.incognitoMode,
            title: Text(work.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
            actions: [
              IconButton(
                tooltip: 'Edit Custom Metadata',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => _openCustomMetadataDialog(work),
              ),
              IconButton(
                tooltip: '4-Axis Rubric & Vibe Tags',
                icon: const Icon(Icons.auto_awesome_outlined),
                onPressed: () => _openVibesAndRatingSheet(work),
              ),
            ],
          ),
          floatingActionButton: (_selectedUnitIds.isNotEmpty || resumeUnit == null)
              ? null
              : AnimatedSlide(
                  duration: const Duration(milliseconds: 220),
                  offset: _fabVisible ? Offset.zero : const Offset(0, 2.2),
                  child: FloatingActionButton.extended(
                    onPressed: () => context.push(
                      '/reader/${Uri.encodeComponent(work.workKey)}/${Uri.encodeComponent(resumeUnit.unitId)}',
                    ),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text(
                      'Resume ${resumeUnit.shortPrefix} ${resumeUnit.formattedNumber}',
                      style: KomaraTypography.numericStyle(null),
                    ),
                  ),
                ),
          body: CustomScrollView(
            controller: _scrollCtrl,
            slivers: [
              // Editorial Hero Header
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 112,
                            child: AspectRatio(
                              aspectRatio: 0.68,
                              child: ClipRRect(
                                borderRadius: KomaraRadii.cardBorder,
                                child: Hero(
                                  tag: 'cover_${work.workKey}',
                                  child: KomaraCoverImage(
                                    coverUrl: work.coverUrl,
                                    title: work.displayTitle,
                                    medium: work.medium,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: KomaraColors.secondarySlate.withValues(alpha: 0.25),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '${work.medium.label} · ${work.status}',
                                    style: Theme.of(context).textTheme.labelSmall,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(work.displayTitle,
                                    style: Theme.of(context).textTheme.headlineSmall),
                                if (work.displayAuthor.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(work.displayAuthor,
                                      style: Theme.of(context).textTheme.bodySmall),
                                ],
                                const SizedBox(height: 10),
                                SegmentedButton<MetadataMode>(
                                  showSelectedIcon: false,
                                  style: const ButtonStyle(
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  segments: const [
                                    ButtonSegment(value: MetadataMode.tracker, label: Text('Tracker')),
                                    ButtonSegment(value: MetadataMode.source, label: Text('Source')),
                                  ],
                                  selected: {work.metadataMode},
                                  onSelectionChanged: (s) async {
                                    await ref
                                        .read(databaseProvider)
                                        .upsertWork(work.copyWith(metadataMode: s.first));
                                    ref.read(libraryRefreshTickProvider.notifier).state++;
                                  },
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Quick Action Row
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.tonalIcon(
                            icon: Icon(work.inShelf ? Icons.bookmark_added_rounded : Icons.bookmark_add_outlined,
                                size: 18),
                            label: Text(work.inShelf ? 'In Shelf' : 'Add to Shelf'),
                            onPressed: () async {
                              await ref
                                  .read(databaseProvider)
                                  .upsertWork(work.copyWith(inShelf: !work.inShelf));
                              ref.read(libraryRefreshTickProvider.notifier).state++;
                              HapticFeedback.lightImpact();
                            },
                          ),
                          OutlinedButton.icon(
                            icon: const Icon(Icons.sync_rounded, size: 18),
                            label: Text(work.trackerStatus ?? 'Track'),
                            onPressed: () => _openTrackerStatusSheet(work),
                          ),
                          OutlinedButton.icon(
                            icon: const Icon(Icons.menu_book_outlined, size: 18),
                            label: const Text('Where to Read'),
                            onPressed: () => _openWhereToReadSheet(work.displayTitle),
                          ),
                          if (work.sourceUrl.startsWith('http'))
                            OutlinedButton.icon(
                              icon: const Icon(Icons.public_rounded, size: 18),
                              label: const Text('WebView'),
                              onPressed: () => context.push(
                                '/webview?url=${Uri.encodeQueryComponent(work.sourceUrl)}&title=${Uri.encodeQueryComponent(work.displayTitle)}',
                              ),
                            ),
                          OutlinedButton.icon(
                            icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                            label: const Text('Migrate'),
                            onPressed: () =>
                                context.push('/migrate/${Uri.encodeComponent(work.workKey)}'),
                          ),
                        ],
                      ),

                      if (work.displaySynopsis.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Text(work.displaySynopsis,
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodyMedium),
                      ],
                      if (work.genres.isNotEmpty || work.vibeTags.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            ...work.vibeTags.map(
                              (v) => Chip(
                                avatar: const Icon(Icons.auto_awesome,
                                    size: 14, color: KomaraColors.tertiaryAmber),
                                label: Text(v),
                                visualDensity: VisualDensity.compact,
                              ),
                            ),
                            ...work.genres.take(6).map(
                              (g) => Chip(
                                label: Text(g),
                                visualDensity: VisualDensity.compact,
                              ),
                            ),
                          ],
                        ),
                      ],

                      const SizedBox(height: 16),
                      if (!settings.hideAllSocialUi)
                        SizedBox(
                          width: double.infinity,
                          child: SegmentedButton<bool>(
                            showSelectedIcon: false,
                            segments: [
                              ButtonSegment(value: false, label: Text('Chapters (${units.length})')),
                              const ButtonSegment(value: true, label: Text('Discussion')),
                            ],
                            selected: {_showDiscussion},
                            onSelectionChanged: (s) => setState(() => _showDiscussion = s.first),
                          ),
                        ),
                    ],
                  ),
                ),
              ),

              if (_showDiscussion && !settings.hideAllSocialUi)
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 460,
                    child: ChapterCommentsSheet(
                      workKey: work.workKey,
                      unitNum: null,
                      workTitle: work.displayTitle,
                      embedded: true,
                    ),
                  ),
                )
              else ...[
                // Chapter filter & sort controls
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (final f in const [
                                  ('all', 'All'),
                                  ('unread', 'Unread'),
                                  ('downloaded', 'Downloaded'),
                                  ('bookmarked', 'Bookmarked'),
                                ])
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: ChoiceChip(
                                      label: Text(f.$2),
                                      selected: _chapterFilter == f.$1,
                                      onSelected: (_) => setState(() => _chapterFilter = f.$1),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: _ascending ? 'Ascending' : 'Descending',
                          icon: Icon(_ascending ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded),
                          onPressed: () => setState(() => _ascending = !_ascending),
                        ),
                      ],
                    ),
                  ),
                ),

                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, idx) {
                      final unit = filteredUnits[idx];
                      final selected = _selectedUnitIds.contains(unit.unitId);

                      // Detect missing chapter gap against adjacent item
                      double? gapCount;
                      if (idx > 0) {
                        final prev = filteredUnits[idx - 1];
                        final diff = (prev.unitNum - unit.unitNum).abs();
                        if (diff > 1.5) {
                          gapCount = diff - 1;
                        }
                      }

                      return Column(
                        children: [
                          if (gapCount != null)
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                              child: Row(
                                children: [
                                  const Expanded(child: Divider()),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 10),
                                    child: Text(
                                      'Missing ${gapCount.round()} chapter(s)',
                                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                            color: KomaraColors.tertiaryAmber,
                                          ),
                                    ),
                                  ),
                                  const Expanded(child: Divider()),
                                ],
                              ),
                            ),
                          ListTile(
                            selected: selected,
                            leading: unit.isBookmarked
                                ? const Icon(Icons.bookmark_rounded, color: KomaraColors.tertiaryAmber)
                                : null,
                            title: Text(
                              '${unit.shortPrefix} ${unit.formattedNumber} · ${unit.title}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: KomaraTypography.numericStyle(
                                Theme.of(context).textTheme.titleSmall?.copyWith(
                                      color: unit.isRead
                                          ? Theme.of(context).colorScheme.onSurfaceVariant
                                          : null,
                                    ),
                              ),
                            ),
                            subtitle: Text(
                              '${DateFormat.yMMMd().format(DateTime.fromMillisecondsSinceEpoch(unit.uploadedAt))}${unit.scanlator.isNotEmpty ? ' · ${unit.scanlator}' : ''}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            trailing: IconButton(
                              tooltip: unit.isDownloaded ? 'Downloaded' : 'Download Chapter',
                              icon: Icon(
                                unit.isDownloaded
                                    ? Icons.download_done_rounded
                                    : Icons.download_for_offline_outlined,
                                color: unit.isDownloaded ? KomaraColors.successJade : null,
                              ),
                              onPressed: () async {
                                final ctrl = DownloadQueueController(
                                  db: ref.read(databaseProvider),
                                  dio: ref.read(httpClientProvider).dio,
                                );
                                await ctrl.enqueueUnit(work: work, unit: unit);
                                ref.read(libraryRefreshTickProvider.notifier).state++;
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('Queued ${unit.shortPrefix} ${unit.formattedNumber}')),
                                );
                              },
                            ),
                            onTap: () {
                              if (_selectedUnitIds.isNotEmpty) {
                                setState(() {
                                  if (selected) {
                                    _selectedUnitIds.remove(unit.unitId);
                                  } else {
                                    _selectedUnitIds.add(unit.unitId);
                                  }
                                });
                              } else {
                                context.push(
                                  '/reader/${Uri.encodeComponent(work.workKey)}/${Uri.encodeComponent(unit.unitId)}',
                                );
                              }
                            },
                            onLongPress: () {
                              HapticFeedback.selectionClick();
                              setState(() => _selectedUnitIds.add(unit.unitId));
                            },
                          ),
                        ],
                      );
                    },
                    childCount: filteredUnits.length,
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 100)),
              ],
            ],
          ),
          bottomSheet: _selectedUnitIds.isEmpty
              ? null
              : Material(
                  elevation: 8,
                  color: Theme.of(context).colorScheme.surfaceContainerHigh,
                  child: SafeArea(
                    top: false,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        IconButton(
                          tooltip: 'Mark Read',
                          icon: const Icon(Icons.done_all_rounded),
                          onPressed: () async {
                            await ref
                                .read(databaseProvider)
                                .setUnitsRead(_selectedUnitIds.toList(), true);
                            setState(() => _selectedUnitIds.clear());
                            ref.read(libraryRefreshTickProvider.notifier).state++;
                          },
                        ),
                        IconButton(
                          tooltip: 'Mark Unread',
                          icon: const Icon(Icons.remove_done_rounded),
                          onPressed: () async {
                            await ref
                                .read(databaseProvider)
                                .setUnitsRead(_selectedUnitIds.toList(), false);
                            setState(() => _selectedUnitIds.clear());
                            ref.read(libraryRefreshTickProvider.notifier).state++;
                          },
                        ),
                        IconButton(
                          tooltip: 'Bookmark',
                          icon: const Icon(Icons.bookmark_add_outlined),
                          onPressed: () async {
                            for (final id in _selectedUnitIds) {
                              await ref.read(databaseProvider).toggleUnitBookmark(id, true);
                            }
                            setState(() => _selectedUnitIds.clear());
                            ref.read(libraryRefreshTickProvider.notifier).state++;
                          },
                        ),
                        IconButton(
                          tooltip: 'Clear Selection',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => setState(() => _selectedUnitIds.clear()),
                        ),
                      ],
                    ),
                  ),
                ),
        );
      },
    );
  }

  Future<void> _openTrackerStatusSheet(WorkRecord work) async {
    const statuses = ['Reading', 'Planning', 'Completed', 'Paused', 'Dropped', 'Repeating'];
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          Text('Tracker Status (AniList / MAL / Kitsu)',
              style: Theme.of(ctx).textTheme.titleLarge),
          const SizedBox(height: 10),
          ...statuses.map(
            (st) => ListTile(
              title: Text(st),
              trailing: work.trackerStatus == st
                  ? const Icon(Icons.check_rounded, color: KomaraColors.primaryVermilion)
                  : null,
              onTap: () async {
                await ref.read(databaseProvider).upsertWork(work.copyWith(trackerStatus: st));
                ref.read(libraryRefreshTickProvider.notifier).state++;
                if (ctx.mounted) Navigator.pop(ctx);
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openWhereToReadSheet(String title) async {
    final links = LegalProviders.whereToReadLinks(title);
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          Text('Official "Where to Read"', style: Theme.of(ctx).textTheme.titleLarge),
          const SizedBox(height: 8),
          ...links.map(
            (entry) => ListTile(
              leading: const Icon(Icons.open_in_new_rounded),
              title: Text(entry['name']!),
              onTap: () async {
                final uri = Uri.parse(entry['url']!);
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openCustomMetadataDialog(WorkRecord work) async {
    final titleCtrl = TextEditingController(text: work.displayTitle);
    final authorCtrl = TextEditingController(text: work.displayAuthor);
    final synopsisCtrl = TextEditingController(text: work.displaySynopsis);

    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit Local Metadata Override'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Title')),
              TextField(controller: authorCtrl, decoration: const InputDecoration(labelText: 'Author')),
              TextField(
                controller: synopsisCtrl,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Synopsis'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (save == true) {
      await ref.read(databaseProvider).upsertWork(
            work.copyWith(
              customOverrides: {
                'title': titleCtrl.text.trim(),
                'author': authorCtrl.text.trim(),
                'synopsis': synopsisCtrl.text.trim(),
              },
            ),
          );
      ref.read(libraryRefreshTickProvider.notifier).state++;
    }
  }

  Future<void> _openVibesAndRatingSheet(WorkRecord work) async {
    const vibes = [
      'Regression',
      'Murim',
      'Slow Burn',
      'Earned Growth',
      'Found Family',
      'Cozy Slice',
      'Psychological',
    ];
    final activeVibes = {...work.vibeTags};
    var rating = _fourAxis;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Vibe & Trope Tags', style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: vibes.map((v) {
                  return FilterChip(
                    label: Text(v),
                    selected: activeVibes.contains(v),
                    onSelected: (sel) => setSheetState(() {
                      if (sel) {
                        activeVibes.add(v);
                      } else {
                        activeVibes.remove(v);
                      }
                    }),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              Text(
                '4-Axis Rubric (${rating.average.toStringAsFixed(1)} / 10)',
                style: KomaraTypography.numericStyle(Theme.of(ctx).textTheme.titleMedium),
              ),
              _AxisSlider(
                label: 'Story',
                value: rating.story,
                onChanged: (v) => setSheetState(() => rating = FourAxisRating(
                      story: v,
                      art: rating.art,
                      pacing: rating.pacing,
                      characters: rating.characters,
                    )),
              ),
              _AxisSlider(
                label: 'Art',
                value: rating.art,
                onChanged: (v) => setSheetState(() => rating = FourAxisRating(
                      story: rating.story,
                      art: v,
                      pacing: rating.pacing,
                      characters: rating.characters,
                    )),
              ),
              _AxisSlider(
                label: 'Pacing',
                value: rating.pacing,
                onChanged: (v) => setSheetState(() => rating = FourAxisRating(
                      story: rating.story,
                      art: rating.art,
                      pacing: v,
                      characters: rating.characters,
                    )),
              ),
              _AxisSlider(
                label: 'Characters',
                value: rating.characters,
                onChanged: (v) => setSheetState(() => rating = FourAxisRating(
                      story: rating.story,
                      art: rating.art,
                      pacing: rating.pacing,
                      characters: v,
                    )),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () async {
                    _fourAxis = rating;
                    await ref.read(databaseProvider).upsertWork(
                          work.copyWith(
                            vibeTags: activeVibes.toList(),
                            personalScore: rating.average,
                          ),
                        );
                    ref.read(libraryRefreshTickProvider.notifier).state++;
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: const Text('Save Vibes & Score'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AxisSlider extends StatelessWidget {
  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  const _AxisSlider({required this.label, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(width: 82, child: Text(label)),
        Expanded(
          child: Slider(
            value: value,
            min: 1,
            max: 10,
            divisions: 18,
            onChanged: onChanged,
          ),
        ),
        Text(
          value.toStringAsFixed(1),
          style: KomaraTypography.numericStyle(Theme.of(context).textTheme.labelMedium),
        ),
      ],
    );
  }
}
