import 'dart:ui';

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
import '../../core/theme/komara_motion.dart';
import '../../core/theme/typography.dart';
import '../downloads/download_worker.dart';
import '../shared/komara_components.dart';
import '../shared/komara_cover.dart';
import '../social/chapter_comments_sheet.dart';

/// Series Detail Screen (`/work/:workKey` — Section 4.2 E).
/// - Blurred Editorial Hero Backdrop fading cleanly into active surface
/// - Hero cover zoom + Tracker/Source metadata toggle + Custom Metadata Edit
/// - Optically balanced equal-width Quick Action Row
/// - Expandable synopsis with smooth AnimatedSize
/// - Sliding `Chapters | Discussion` segmented switch
/// - Missing Chapter Gap dividers + Floating animated batch toolbar + Auto-hiding Resume FAB
class WorkDetailScreen extends ConsumerStatefulWidget {
  final String workKey;

  const WorkDetailScreen({super.key, required this.workKey});

  @override
  ConsumerState<WorkDetailScreen> createState() => _WorkDetailScreenState();
}

class _WorkDetailScreenState extends ConsumerState<WorkDetailScreen> {
  final ScrollController _scrollCtrl = ScrollController();
  bool _fabVisible = true;
  bool _showAppBarTitle = false;
  bool _synopsisExpanded = false;
  bool _showDiscussion = false;
  bool _ascending = false;
  String _chapterFilter = 'all'; // all, unread, downloaded, bookmarked
  final Set<String> _selectedUnitIds = {};
  FourAxisRating _fourAxis = const FourAxisRating();

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final dir = _scrollCtrl.position.userScrollDirection;
    final pastHero = _scrollCtrl.offset > 150;
    bool changed = false;
    bool nextFab = _fabVisible;
    bool nextTitle = _showAppBarTitle;

    if (dir == ScrollDirection.reverse && _fabVisible) {
      nextFab = false;
      changed = true;
    } else if (dir == ScrollDirection.forward && !_fabVisible) {
      nextFab = true;
      changed = true;
    }
    if (pastHero != _showAppBarTitle) {
      nextTitle = pastHero;
      changed = true;
    }
    if (changed) {
      setState(() {
        _fabVisible = nextFab;
        _showAppBarTitle = nextTitle;
      });
    }
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final incognito = ref.watch(settingsProvider.select((s) => s.incognitoMode));
    final hideSocial = ref.watch(settingsProvider.select((s) => s.hideAllSocialUi));
    final workAsync = ref.watch(workDetailProvider(widget.workKey));
    final unitsAsync = ref.watch(workUnitsProvider(widget.workKey));
    final scheme = Theme.of(context).colorScheme;
    final canvas = Theme.of(context).scaffoldBackgroundColor;

    return workAsync.when(
      loading: () => const Scaffold(
        body: Center(child: CircularProgressIndicator(strokeWidth: 2.2)),
      ),
      error: (e, _) => Scaffold(
        appBar: AppBar(),
        body: KomaraEmptyState(
          icon: Icons.error_outline_rounded,
          title: 'Unable to load series',
          message: '$e',
        ),
      ),
      data: (work) {
        if (work == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Not Found')),
            body: const KomaraEmptyState(
              icon: Icons.menu_book_outlined,
              title: 'Series not found',
              message: 'This title is not present in your local database.',
            ),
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

        final ascUnits = [...units]..sort((a, b) => a.unitNum.compareTo(b.unitNum));
        final resumeUnit = ascUnits.where((u) => !u.isRead).firstOrNull ?? ascUnits.lastOrNull;

        return Scaffold(
          appBar: buildKomaraAppBar(
            context: context,
            incognito: incognito,
            title: AnimatedOpacity(
              duration: const Duration(milliseconds: 200),
              opacity: _showAppBarTitle ? 1.0 : 0.0,
              child: Text(
                work.displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            actions: [
              IconButton(
                tooltip: 'Edit Local Metadata',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => _openCustomMetadataDialog(work),
              ),
              IconButton(
                tooltip: 'Vibe Tags & 4-Axis Score',
                icon: const Icon(Icons.auto_awesome_outlined),
                onPressed: () => _openVibesAndRatingSheet(work),
              ),
            ],
          ),
          floatingActionButton: (_selectedUnitIds.isNotEmpty || resumeUnit == null)
              ? null
              : AnimatedSlide(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  offset: _fabVisible ? Offset.zero : const Offset(0, 2.2),
                  child: AnimatedScale(
                    duration: const Duration(milliseconds: 200),
                    scale: _fabVisible ? 1.0 : 0.9,
                    child: FloatingActionButton.extended(
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        context.push(
                          '/reader/${Uri.encodeComponent(work.workKey)}/${Uri.encodeComponent(resumeUnit.unitId)}',
                        );
                      },
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: Text(
                        'Resume ${resumeUnit.shortPrefix} ${resumeUnit.formattedNumber}',
                        style: KomaraTypography.numericStyle(null),
                      ),
                    ),
                  ),
                ),
          body: Stack(
            children: [
              CustomScrollView(
                controller: _scrollCtrl,
                physics: const BouncingScrollPhysics(),
                slivers: [
                  // Cinematic Blurred Editorial Hero Header
                  SliverToBoxAdapter(
                    child: Stack(
                      children: [
                        // Subtle blurred backdrop fading cleanly into canvas
                        Positioned.fill(
                          child: ClipRect(
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Opacity(
                                  opacity: 0.22,
                                  child: ImageFiltered(
                                    imageFilter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                                    child: KomaraCoverImage(
                                      coverUrl: work.coverUrl,
                                      title: work.displayTitle,
                                      medium: work.medium,
                                      memCacheWidth: 160,
                                    ),
                                  ),
                                ),
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        canvas.withValues(alpha: 0.25),
                                        canvas.withValues(alpha: 0.85),
                                        canvas,
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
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
                                      child: Container(
                                        decoration: BoxDecoration(
                                          borderRadius: KomaraRadii.cardBorder,
                                          border: Border.all(
                                            color: scheme.outlineVariant.withValues(alpha: 0.8),
                                          ),
                                        ),
                                        clipBehavior: Clip.antiAlias,
                                        child: Hero(
                                          tag: 'cover_${work.workKey}',
                                          child: KomaraCoverImage(
                                            coverUrl: work.coverUrl,
                                            title: work.displayTitle,
                                            medium: work.medium,
                                            memCacheWidth: 360,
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
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: scheme.surfaceContainerHigh,
                                            borderRadius: BorderRadius.circular(7),
                                          ),
                                          child: Text(
                                            '${work.medium.label} · ${work.status}',
                                            style: Theme.of(context).textTheme.labelSmall,
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          work.displayTitle,
                                          style: Theme.of(context)
                                              .textTheme
                                              .headlineSmall
                                              ?.copyWith(height: 1.18),
                                        ),
                                        if (work.displayAuthor.isNotEmpty) ...[
                                          const SizedBox(height: 4),
                                          Text(
                                            work.displayAuthor,
                                            style: Theme.of(context).textTheme.bodySmall,
                                          ),
                                        ],
                                        const SizedBox(height: 12),
                                        SizedBox(
                                          width: 184,
                                          child: KomaraSegmentedBar<MetadataMode>(
                                            height: 34,
                                            segments: const [
                                              (MetadataMode.tracker, 'Tracker'),
                                              (MetadataMode.source, 'Source'),
                                            ],
                                            selected: work.metadataMode,
                                            onChanged: (mode) async {
                                              await ref.read(databaseProvider).upsertWork(
                                                    work.copyWith(metadataMode: mode),
                                                  );
                                              ref.read(libraryRefreshTickProvider.notifier).state++;
                                            },
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 18),

                              // Optically balanced equal-width Quick Action Bar
                              Container(
                                padding: const EdgeInsets.symmetric(vertical: 6),
                                decoration: BoxDecoration(
                                  color: scheme.surfaceContainerLow,
                                  borderRadius: KomaraRadii.cardBorder,
                                  border: Border.all(
                                    color: scheme.outlineVariant.withValues(alpha: 0.7),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    _QuickActionCell(
                                      icon: work.inShelf
                                          ? Icons.bookmark_added_rounded
                                          : Icons.bookmark_add_outlined,
                                      label: work.inShelf ? 'In Shelf' : 'Add',
                                      active: work.inShelf,
                                      onTap: () async {
                                        await ref.read(databaseProvider).upsertWork(
                                              work.copyWith(inShelf: !work.inShelf),
                                            );
                                        ref.read(libraryRefreshTickProvider.notifier).state++;
                                        HapticFeedback.lightImpact();
                                      },
                                    ),
                                    _QuickActionCell(
                                      icon: Icons.sync_rounded,
                                      label: work.trackerStatus ?? 'Track',
                                      active: work.trackerStatus != null,
                                      onTap: () => _openTrackerStatusSheet(work),
                                    ),
                                    _QuickActionCell(
                                      icon: Icons.menu_book_outlined,
                                      label: 'Official',
                                      onTap: () => _openWhereToReadSheet(work.displayTitle),
                                    ),
                                    if (work.sourceUrl.startsWith('http'))
                                      _QuickActionCell(
                                        icon: Icons.public_rounded,
                                        label: 'WebView',
                                        onTap: () => context.push(
                                          '/webview?url=${Uri.encodeQueryComponent(work.sourceUrl)}&title=${Uri.encodeQueryComponent(work.displayTitle)}',
                                        ),
                                      ),
                                    _QuickActionCell(
                                      icon: Icons.swap_horiz_rounded,
                                      label: 'Migrate',
                                      onTap: () => context.push(
                                        '/migrate/${Uri.encodeComponent(work.workKey)}',
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              // Smoothly expandable editorial synopsis
                              if (work.displaySynopsis.isNotEmpty) ...[
                                const SizedBox(height: 14),
                                GestureDetector(
                                  onTap: () =>
                                      setState(() => _synopsisExpanded = !_synopsisExpanded),
                                  child: AnimatedSize(
                                    duration: const Duration(milliseconds: 220),
                                    curve: Curves.easeOutCubic,
                                    alignment: Alignment.topCenter,
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          work.displaySynopsis,
                                          maxLines: _synopsisExpanded ? null : 3,
                                          overflow: _synopsisExpanded
                                              ? TextOverflow.visible
                                              : TextOverflow.ellipsis,
                                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                                color: scheme.onSurfaceVariant,
                                              ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          _synopsisExpanded ? 'Show less' : 'Read more',
                                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                                color: scheme.primary,
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],

                              if (work.genres.isNotEmpty || work.vibeTags.isNotEmpty) ...[
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    ...work.vibeTags.map(
                                      (v) => Chip(
                                        avatar: const Icon(
                                          Icons.auto_awesome,
                                          size: 13,
                                          color: KomaraColors.tertiaryAmber,
                                        ),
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

                              if (!hideSocial) ...[
                                const SizedBox(height: 16),
                                KomaraSegmentedBar<bool>(
                                  segments: [
                                    (false, 'Chapters (${units.length})'),
                                    (true, 'Discussion'),
                                  ],
                                  selected: _showDiscussion,
                                  onChanged: (v) => setState(() => _showDiscussion = v),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  if (_showDiscussion && !hideSocial)
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: 480,
                        child: ChapterCommentsSheet(
                          workKey: work.workKey,
                          unitNum: null,
                          workTitle: work.displayTitle,
                          embedded: true,
                        ),
                      ),
                    )
                  else ...[
                    // Chapter filter & sort row
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 2, 12, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                physics: const BouncingScrollPhysics(),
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
                                          onSelected: (_) {
                                            HapticFeedback.selectionClick();
                                            setState(() => _chapterFilter = f.$1);
                                          },
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: _ascending ? 'Ascending' : 'Descending',
                              icon: AnimatedRotation(
                                turns: _ascending ? 0.5 : 0.0,
                                duration: const Duration(milliseconds: 200),
                                child: const Icon(Icons.arrow_downward_rounded),
                              ),
                              onPressed: () {
                                HapticFeedback.selectionClick();
                                setState(() => _ascending = !_ascending);
                              },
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
                                    ? const Icon(
                                        Icons.bookmark_rounded,
                                        color: KomaraColors.tertiaryAmber,
                                      )
                                    : null,
                                title: Text(
                                  '${unit.shortPrefix} ${unit.formattedNumber} · ${unit.title}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: KomaraTypography.numericStyle(
                                    Theme.of(context).textTheme.titleSmall?.copyWith(
                                          color: unit.isRead ? scheme.onSurfaceVariant : null,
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
                                    HapticFeedback.selectionClick();
                                    final ctrl = DownloadQueueController(
                                      db: ref.read(databaseProvider),
                                      dio: ref.read(httpClientProvider).dio,
                                    );
                                    await ctrl.enqueueUnit(work: work, unit: unit);
                                    ref.read(libraryRefreshTickProvider.notifier).state++;
                                    if (!context.mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Queued ${unit.shortPrefix} ${unit.formattedNumber}',
                                        ),
                                      ),
                                    );
                                  },
                                ),
                                onTap: () {
                                  if (_selectedUnitIds.isNotEmpty) {
                                    HapticFeedback.selectionClick();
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
                              const Divider(indent: 16, endIndent: 16),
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

              // Smooth floating batch action dock for selected chapters
              Positioned(
                left: 16,
                right: 16,
                bottom: 14,
                child: AnimatedSlide(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  offset: _selectedUnitIds.isEmpty ? const Offset(0, 1.8) : Offset.zero,
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 180),
                    opacity: _selectedUnitIds.isEmpty ? 0.0 : 1.0,
                    child: IgnorePointer(
                      ignoring: _selectedUnitIds.isEmpty,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: scheme.outlineVariant),
                        ),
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
                  ),
                ),
              ),
            ],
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
          Text('Tracker Status', style: Theme.of(ctx).textTheme.titleLarge),
          const SizedBox(height: 10),
          KomaraGroupedSection(
            margin: EdgeInsets.zero,
            dividerIndent: 16,
            children: statuses.map((st) {
              return ListTile(
                title: Text(st),
                trailing: work.trackerStatus == st
                    ? Icon(Icons.check_rounded, color: Theme.of(ctx).colorScheme.primary)
                    : null,
                onTap: () async {
                  await ref.read(databaseProvider).upsertWork(work.copyWith(trackerStatus: st));
                  ref.read(libraryRefreshTickProvider.notifier).state++;
                  if (ctx.mounted) Navigator.pop(ctx);
                },
              );
            }).toList(),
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
          const SizedBox(height: 10),
          KomaraGroupedSection(
            margin: EdgeInsets.zero,
            dividerIndent: 56,
            children: links.map((entry) {
              return ListTile(
                leading: const Icon(Icons.open_in_new_rounded, size: 19),
                title: Text(entry['name']!),
                onTap: () async {
                  final uri = Uri.parse(entry['url']!);
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                },
              );
            }).toList(),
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
        title: const Text('Edit Local Metadata'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Title')),
              const SizedBox(height: 10),
              TextField(controller: authorCtrl, decoration: const InputDecoration(labelText: 'Author')),
              const SizedBox(height: 10),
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

class _QuickActionCell extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _QuickActionCell({
    required this.icon,
    required this.label,
    this.active = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = active ? scheme.primary : scheme.onSurface;
    return Expanded(
      child: KomaraPressScale(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 21, color: fg),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: active ? scheme.primary : scheme.onSurfaceVariant,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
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
