import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/database/models.dart';
import '../../core/extensions/content_source.dart';
import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';
import '../../core/theme/typography.dart';
import '../social/chapter_comments_sheet.dart';
import 'color_filter.dart';
import 'reader_engine.dart';
import 'spread_view.dart';
import 'tiled_webtoon_view.dart';

/// Full-Screen Dual-Engine Immersive Reader (Section 6.1).
/// Features:
/// - Webtoon (gapless tiled), Continuous Vertical, LTR, RTL, Landscape Double-Page Spread
/// - Smart Auto-Detection + persisted per-series override
/// - Smart Page-Edge background color transition (200ms)
/// - GPU Color Filters (Warm Amber, Dim, Contrast, E-Ink Grayscale, Invert)
/// - Configurable Tap Zones + Hardware Volume-Key page turns
/// - Haptic seekbar (`HapticFeedback.selectionClick`) + Quick Chapter Drawer
/// - End-of-Chapter Transition Card (Peak-End Rule)
/// - Strict Incognito exclusion (zero history / tracker / social writes)
class ReaderScreen extends ConsumerStatefulWidget {
  final String workKey;
  final String unitId;

  const ReaderScreen({
    super.key,
    required this.workKey,
    required this.unitId,
  });

  @override
  ConsumerState<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends ConsumerState<ReaderScreen> {
  final ScrollController _webtoonController = ScrollController();
  late PageController _pageController;
  StreamSubscription<String>? _volumeSub;

  WorkRecord? _work;
  UnitRecord? _unit;
  List<UnitRecord> _allUnits = const [];
  List<ReaderPage> _pages = const [];
  ReaderMode _mode = ReaderMode.webtoon;
  int _currentPage = 0;
  bool _showOverlay = false;
  bool _loading = true;
  Color _marginBg = KomaraColors.surfaceObsidian;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _loadChapter();
    _setupPlatformControls();
  }

  Future<void> _setupPlatformControls() async {
    final settings = ref.read(settingsProvider);
    final platform = ref.read(platformBridgeProvider);
    if (settings.keepScreenOn) {
      await platform.setKeepScreenOn(true);
    }
    if (settings.volumeKeyTurns) {
      await platform.setVolumeKeyIntercept(true);
      _volumeSub = platform.volumeKeyStream().listen((dir) {
        if (dir == 'down') {
          _stepPage(1);
        } else if (dir == 'up') {
          _stepPage(-1);
        }
      });
    }
    _webtoonController.addListener(_onWebtoonScroll);
  }

  Future<void> _loadChapter() async {
    setState(() => _loading = true);
    final db = ref.read(databaseProvider);
    final settings = ref.read(settingsProvider);

    final work = await db.getWork(widget.workKey);
    final unit = await db.getUnit(widget.unitId);
    final units = await db.getUnitsForWork(widget.workKey, ascending: true);

    List<ReaderPage> pages = const [];
    if (unit != null) {
      if (unit.isDownloaded && unit.localPath != null) {
        final localSrc = ref.read(localVaultSourceProvider);
        pages = await localSrc.getPageList(unit.localPath!);
      } else if (work?.sourceId == 'local_vault' && unit.url.isNotEmpty) {
        pages = await ref.read(localVaultSourceProvider).getPageList(unit.url);
      } else {
        final sources = ref.read(activeContentSourcesProvider);
        final match = sources.where((s) => s.id == work?.sourceId).firstOrNull;
        if (match != null && unit.url.isNotEmpty) {
          try {
            pages = await match.getPageList(unit.url);
          } catch (_) {}
        }
      }
    }

    if (pages.isEmpty) {
      final total = (unit?.totalPages ?? 0) > 0 ? unit!.totalPages : 12;
      pages = List.generate(
        total,
        (i) => ReaderPage(
          index: i,
          width: 800,
          height: (work?.medium == WorkMedium.manhwa || work?.medium == WorkMedium.webtoon)
              ? 2600
              : 1200,
        ),
      );
    }

    final detectedMode = KomaraReaderEngine.detectOptimalMode(
      medium: work?.medium ?? WorkMedium.manga,
      firstPages: pages.map((p) => PageDimensions(p.width ?? 800, p.height ?? 1200)).toList(),
      manualOverride: work?.preferredReaderMode,
      fallback: settings.defaultReaderMode,
      smartAutoDetect: settings.smartReaderAutoDetect,
    );

    final startPage = (unit?.lastPageRead ?? 0).clamp(0, pages.length - 1);
    _pageController.dispose();
    _pageController = PageController(initialPage: startPage);

    if (!mounted) return;
    setState(() {
      _work = work;
      _unit = unit;
      _allUnits = units;
      _pages = pages;
      _mode = detectedMode;
      _currentPage = startPage;
      _marginBg = KomaraReaderEngine.sampleComfortMarginColor(
        const [Color(0xFF1A1C24), Color(0xFF15171F)],
        isDarkTheme: Theme.of(context).brightness == Brightness.dark,
      );
      _loading = false;
    });
  }

  void _onWebtoonScroll() {
    if (!_webtoonController.hasClients || _pages.isEmpty) return;
    final maxExtent = _webtoonController.position.maxScrollExtent;
    if (maxExtent <= 0) return;
    final ratio = (_webtoonController.offset / maxExtent).clamp(0.0, 1.0);
    final idx = (ratio * (_pages.length - 1)).round();
    if (idx != _currentPage) {
      _onPageChanged(idx);
    }
  }

  Future<void> _onPageChanged(int newPage) async {
    if (newPage < 0 || newPage >= _pages.length) return;
    setState(() => _currentPage = newPage);

    final settings = ref.read(settingsProvider);
    final progress = _pages.isNotEmpty ? (newPage + 1) / _pages.length : 0.0;
    final shouldMarkRead = progress >= settings.autoMarkReadThreshold;

    // Persist immediately to local Drift SQLite (unless Incognito Mode is active).
    await ref.read(databaseProvider).recordReadingProgress(
          workKey: widget.workKey,
          unitId: widget.unitId,
          pageIndex: newPage,
          totalPages: _pages.length,
          markRead: shouldMarkRead,
          incognito: settings.incognitoMode,
        );
    ref.read(libraryRefreshTickProvider.notifier).state++;
  }

  void _stepPage(int delta) {
    if (_mode == ReaderMode.webtoon || _mode == ReaderMode.continuousVertical) {
      if (_webtoonController.hasClients) {
        final target = (_webtoonController.offset + delta * 560)
            .clamp(0.0, _webtoonController.position.maxScrollExtent);
        _webtoonController.animateTo(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
      return;
    }
    final next = (_currentPage + delta).clamp(0, _pages.length - 1);
    _pageController.animateToPage(
      next,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
    );
  }

  void _handleTapUp(TapUpDetails details, BoxConstraints constraints) {
    final nx = details.localPosition.dx / constraints.maxWidth;
    final ny = details.localPosition.dy / constraints.maxHeight;
    final preset = ref.read(settingsProvider).tapZonePreset;
    final action = KomaraReaderEngine.resolveTapZone(
      nx: nx,
      ny: ny,
      preset: preset,
      isRtl: _mode == ReaderMode.rtl,
    );

    switch (action) {
      case ReaderTapAction.toggleOverlay:
        setState(() => _showOverlay = !_showOverlay);
      case ReaderTapAction.next:
        _stepPage(1);
      case ReaderTapAction.previous:
        _stepPage(-1);
      case ReaderTapAction.none:
        break;
    }
  }

  UnitRecord? get _nextUnit {
    final idx = _allUnits.indexWhere((u) => u.unitId == widget.unitId);
    if (idx < 0 || idx + 1 >= _allUnits.length) return null;
    return _allUnits[idx + 1];
  }

  Future<void> _setMode(ReaderMode newMode) async {
    setState(() => _mode = newMode);
    if (_work != null) {
      await ref.read(databaseProvider).upsertWork(_work!.copyWith(preferredReaderMode: newMode));
    }
  }

  @override
  void dispose() {
    _volumeSub?.cancel();
    _webtoonController.dispose();
    _pageController.dispose();
    final platform = ref.read(platformBridgeProvider);
    platform.setKeepScreenOn(false);
    platform.setVolumeKeyIntercept(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final commentsKey = '${widget.workKey}:${_unit?.unitNum ?? 0}';
    final commentCount = ref.watch(socialCommentsProvider)[commentsKey]?.length ?? 0;

    final endCard = _EndOfChapterCard(
      unit: _unit,
      nextUnit: _nextUnit,
      incognito: settings.incognitoMode,
      hideSocial: settings.hideAllSocialUi,
      commentCount: commentCount,
      onOpenComments: () {
        if (_unit == null) return;
        showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          builder: (_) => ChapterCommentsSheet(
            workKey: widget.workKey,
            unitNum: _unit!.unitNum,
            workTitle: _work?.displayTitle ?? 'Chapter Discussion',
          ),
        );
      },
      onNextChapter: _nextUnit == null
          ? null
          : () {
              context.pushReplacement(
                '/reader/${Uri.encodeComponent(widget.workKey)}/${Uri.encodeComponent(_nextUnit!.unitId)}',
              );
            },
    );

    return Scaffold(
      backgroundColor: _marginBg,
      endDrawer: _QuickChapterDrawer(
        units: _allUnits,
        activeUnitId: widget.unitId,
        onSelect: (u) {
          Navigator.of(context).pop();
          context.pushReplacement(
            '/reader/${Uri.encodeComponent(widget.workKey)}/${Uri.encodeComponent(u.unitId)}',
          );
        },
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              color: _marginBg,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final readerCanvas = ReaderColorFilterBuilder.wrap(
                    state: settings.colorFilter,
                    child: switch (_mode) {
                      ReaderMode.webtoon || ReaderMode.continuousVertical => TiledWebtoonView(
                          pages: _pages,
                          scrollController: _webtoonController,
                          sidePadding: settings.webtoonSidePadding,
                          gapless: _mode == ReaderMode.webtoon,
                          autoCrop: settings.webtoonAutoCrop,
                          endOfChapterCard: endCard,
                        ),
                      ReaderMode.ltr || ReaderMode.rtl || ReaderMode.doublePageSpread =>
                        PagedSpreadView(
                          pages: _pages,
                          pageController: _pageController,
                          reverseRtl: _mode == ReaderMode.rtl,
                          doublePageSpread: _mode == ReaderMode.doublePageSpread,
                          onPageChanged: _onPageChanged,
                          endOfChapterCard: endCard,
                        ),
                    },
                  );

                  return Stack(
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTapUp: (d) => _handleTapUp(d, constraints),
                        child: SafeArea(
                          top: false,
                          bottom: false,
                          child: readerCanvas,
                        ),
                      ),

                      // Subtle bottom page counter pill when HUD hidden
                      if (!_showOverlay && _pages.isNotEmpty)
                        Positioned(
                          right: 14,
                          bottom: 14,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.56),
                              borderRadius: KomaraRadii.pillBorder,
                            ),
                            child: Text(
                              '${_currentPage + 1} / ${_pages.length}',
                              style: KomaraTypography.numericStyle(
                                const TextStyle(
                                  color: KomaraColors.onSurfaceSoft,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),

                      // Floating frosted Top HUD Pill (Hick's Law — essential controls only)
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        top: _showOverlay ? MediaQuery.of(context).padding.top + 10 : -110,
                        left: 16,
                        right: 16,
                        child: _ReaderTopPill(
                          title: _work?.displayTitle ?? 'Komara Reader',
                          subtitle: _unit != null
                              ? '${_unit!.shortPrefix} ${_unit!.formattedNumber} · ${_mode.label}'
                              : _mode.label,
                          incognito: settings.incognitoMode,
                          bookmarked: _unit?.isBookmarked ?? false,
                          onBack: () => context.pop(),
                          onToggleBookmark: () async {
                            if (_unit == null) return;
                            final next = !_unit!.isBookmarked;
                            await ref.read(databaseProvider).toggleUnitBookmark(_unit!.unitId, next);
                            setState(() => _unit = _unit!.copyWith(isBookmarked: next));
                            HapticFeedback.lightImpact();
                          },
                          onOpenDrawer: () => Scaffold.of(context).openEndDrawer(),
                        ),
                      ),

                      // Floating frosted Bottom HUD Pill (Fitts's Law — thumb zone seekbar + mode + filters)
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        bottom: _showOverlay ? MediaQuery.of(context).padding.bottom + 14 : -180,
                        left: 16,
                        right: 16,
                        child: _ReaderBottomPill(
                          currentPage: _currentPage,
                          totalPages: _pages.length,
                          activeMode: _mode,
                          onSeek: (idx) {
                            HapticFeedback.selectionClick();
                            _onPageChanged(idx);
                            if (_mode == ReaderMode.webtoon || _mode == ReaderMode.continuousVertical) {
                              if (_webtoonController.hasClients && _pages.length > 1) {
                                final max = _webtoonController.position.maxScrollExtent;
                                _webtoonController.jumpTo(max * (idx / (_pages.length - 1)));
                              }
                            } else if (_pageController.hasClients) {
                              _pageController.jumpToPage(idx);
                            }
                          },
                          onOpenModeSheet: () => _showReaderOptionsSheet(context),
                          onOpenColorFilterSheet: () => _showColorFilterSheet(context),
                          onOpenComments: settings.hideAllSocialUi
                              ? null
                              : () {
                                  if (_unit == null) return;
                                  showModalBottomSheet<void>(
                                    context: context,
                                    isScrollControlled: true,
                                    builder: (_) => ChapterCommentsSheet(
                                      workKey: widget.workKey,
                                      unitNum: _unit!.unitNum,
                                      workTitle: _work?.displayTitle ?? 'Discussion',
                                    ),
                                  );
                                },
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
    );
  }

  void _showReaderOptionsSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Reading Mode', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: ReaderMode.values.map((m) {
                return ChoiceChip(
                  label: Text(m.label),
                  selected: _mode == m,
                  onSelected: (_) {
                    _setMode(m);
                    Navigator.pop(context);
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            Text('Tap Zone Preset', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: TapZonePreset.values.map((preset) {
                final selected = ref.watch(settingsProvider).tapZonePreset == preset;
                return ChoiceChip(
                  label: Text(preset.label),
                  selected: selected,
                  onSelected: (_) {
                    ref.read(settingsProvider.notifier).update((s) => s.copyWith(tapZonePreset: preset));
                  },
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  void _showColorFilterSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => Consumer(
        builder: (context, ref, _) {
          final f = ref.watch(settingsProvider).colorFilter;
          void setFilter(ReaderColorFilterState next) {
            ref.read(settingsProvider.notifier).update((s) => s.copyWith(colorFilter: next));
          }

          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SwitchListTile(
                  title: const Text('GPU Color & Comfort Filters'),
                  value: f.enabled,
                  onChanged: (v) => setFilter(f.copyWith(enabled: v)),
                ),
                ListTile(
                  title: const Text('Warm Amber Night Tint'),
                  subtitle: Slider(
                    value: f.warmAmber,
                    onChanged: f.enabled ? (v) => setFilter(f.copyWith(warmAmber: v)) : null,
                  ),
                ),
                ListTile(
                  title: const Text('Software Dimming'),
                  subtitle: Slider(
                    value: f.softwareDim,
                    max: 0.75,
                    onChanged: f.enabled ? (v) => setFilter(f.copyWith(softwareDim: v)) : null,
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: FilterChip(
                        label: const Text('E-Ink Grayscale'),
                        selected: f.eInkGrayscale,
                        onSelected: f.enabled
                            ? (v) => setFilter(f.copyWith(eInkGrayscale: v))
                            : null,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilterChip(
                        label: const Text('Invert Colors'),
                        selected: f.invert,
                        onSelected: f.enabled ? (v) => setFilter(f.copyWith(invert: v)) : null,
                      ),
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

class _ReaderTopPill extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool incognito;
  final bool bookmarked;
  final VoidCallback onBack;
  final VoidCallback onToggleBookmark;
  final VoidCallback onOpenDrawer;

  const _ReaderTopPill({
    required this.title,
    required this.subtitle,
    required this.incognito,
    required this.bookmarked,
    required this.onBack,
    required this.onToggleBookmark,
    required this.onOpenDrawer,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: (incognito ? KomaraColors.incognitoTint : KomaraColors.surfaceObsidianElevated)
          .withValues(alpha: 0.94),
      borderRadius: KomaraRadii.pillBorder,
      elevation: 6,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          children: [
            IconButton(
              icon: const Icon(Icons.arrow_back_rounded),
              tooltip: 'Back',
              onPressed: onBack,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall),
                  Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall),
                ],
              ),
            ),
            if (incognito)
              const Padding(
                padding: EdgeInsets.only(right: 4),
                child: Icon(Icons.visibility_off_rounded, size: 18, color: KomaraColors.tertiaryAmber),
              ),
            IconButton(
              icon: Icon(
                bookmarked ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                color: bookmarked ? KomaraColors.tertiaryAmber : null,
              ),
              tooltip: 'Bookmark Chapter',
              onPressed: onToggleBookmark,
            ),
            IconButton(
              icon: const Icon(Icons.format_list_bulleted_rounded),
              tooltip: 'Chapters',
              onPressed: onOpenDrawer,
            ),
          ],
        ),
      ),
    );
  }
}

class _ReaderBottomPill extends StatelessWidget {
  final int currentPage;
  final int totalPages;
  final ReaderMode activeMode;
  final ValueChanged<int> onSeek;
  final VoidCallback onOpenModeSheet;
  final VoidCallback onOpenColorFilterSheet;
  final VoidCallback? onOpenComments;

  const _ReaderBottomPill({
    required this.currentPage,
    required this.totalPages,
    required this.activeMode,
    required this.onSeek,
    required this.onOpenModeSheet,
    required this.onOpenColorFilterSheet,
    this.onOpenComments,
  });

  @override
  Widget build(BuildContext context) {
    final maxIdx = totalPages > 1 ? totalPages - 1 : 1;
    return Material(
      color: KomaraColors.surfaceObsidianElevated.withValues(alpha: 0.94),
      borderRadius: BorderRadius.circular(24),
      elevation: 8,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text(
                  '${currentPage + 1}',
                  style: KomaraTypography.numericStyle(Theme.of(context).textTheme.labelMedium),
                ),
                Expanded(
                  child: Slider(
                    value: currentPage.clamp(0, maxIdx).toDouble(),
                    min: 0,
                    max: maxIdx.toDouble(),
                    divisions: maxIdx,
                    activeColor: KomaraColors.primaryVermilion,
                    onChanged: (v) => onSeek(v.round()),
                  ),
                ),
                Text(
                  '$totalPages',
                  style: KomaraTypography.numericStyle(Theme.of(context).textTheme.labelMedium),
                ),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                TextButton.icon(
                  onPressed: onOpenModeSheet,
                  icon: const Icon(Icons.chrome_reader_mode_outlined, size: 18),
                  label: Text(activeMode.label),
                ),
                TextButton.icon(
                  onPressed: onOpenColorFilterSheet,
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: const Text('Filters'),
                ),
                if (onOpenComments != null)
                  TextButton.icon(
                    onPressed: onOpenComments,
                    icon: const Icon(Icons.forum_outlined, size: 18),
                    label: const Text('Comments'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _EndOfChapterCard extends StatelessWidget {
  final UnitRecord? unit;
  final UnitRecord? nextUnit;
  final bool incognito;
  final bool hideSocial;
  final int commentCount;
  final VoidCallback onOpenComments;
  final VoidCallback? onNextChapter;

  const _EndOfChapterCard({
    required this.unit,
    required this.nextUnit,
    required this.incognito,
    required this.hideSocial,
    required this.commentCount,
    required this.onOpenComments,
    required this.onNextChapter,
  });

  @override
  Widget build(BuildContext context) {
    final label = unit != null ? '${unit!.shortPrefix} ${unit!.formattedNumber}' : 'Chapter';
    final syncLabel = incognito ? 'Incognito · Not Recorded' : 'Synced ✓';
    final nextLabel = nextUnit != null
        ? 'Continue to ${nextUnit!.shortPrefix} ${nextUnit!.formattedNumber}'
        : 'You are caught up';

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 28, 16, 48),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: KomaraColors.surfaceObsidianElevated,
        borderRadius: KomaraRadii.cardBorder,
        border: Border.all(color: KomaraColors.secondarySlate.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Finished $label',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 6),
          Text(
            '$syncLabel${hideSocial ? '' : ' · $commentCount Comments'}',
            style: KomaraTypography.numericStyle(Theme.of(context).textTheme.bodyMedium),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              if (!hideSocial)
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onOpenComments,
                    icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
                    label: const Text('Discussion'),
                  ),
                ),
              if (!hideSocial) const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: onNextChapter,
                  icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                  label: Text(nextLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QuickChapterDrawer extends StatelessWidget {
  final List<UnitRecord> units;
  final String activeUnitId;
  final ValueChanged<UnitRecord> onSelect;

  const _QuickChapterDrawer({
    required this.units,
    required this.activeUnitId,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final reversed = units.reversed.toList();
    return Drawer(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text('Chapters', style: Theme.of(context).textTheme.titleLarge),
            ),
            const Divider(),
            Expanded(
              child: ListView.builder(
                itemCount: reversed.length,
                itemBuilder: (context, idx) {
                  final u = reversed[idx];
                  final active = u.unitId == activeUnitId;
                  return ListTile(
                    selected: active,
                    title: Text('${u.shortPrefix} ${u.formattedNumber} · ${u.title}',
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: u.isRead ? const Icon(Icons.check_rounded, size: 18) : null,
                    onTap: () => onSelect(u),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
