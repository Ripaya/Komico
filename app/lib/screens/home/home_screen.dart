import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/komico_theme.dart';
import '../../modules/browser/browse_screen.dart';
import '../../modules/browser/cloudflare_webview.dart';
import '../../modules/fetcher/extension_source.dart';
import '../../modules/fetcher/fetcher_providers.dart';
import '../../modules/manager/deduplicator.dart';
import '../../modules/manager/manager_providers.dart';
import '../../modules/manager/models.dart';
import '../../modules/reader/reader_screen.dart';

/// Tab 1: Home (Section 6)
/// Exact Vertical Layout Order:
/// 1. Continue Reading Card
/// 2. Library Section (with shelf filter pills: All, Reading, Completed, Plan to Read, Downloaded + "View All")
/// 3. Recommendations (horizontal carousel filtered by Liked/Neutral, strictly excluding Disliked)
/// 4. Popular (2-column mobile / 3-column tablet grid aggregated from active extensions)
/// Header: Minimal collapsible header with ONLY a single Search icon on the right (no clutter, no [?]).
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({
    super.key,
    required this.onJumpToBrowseSearch,
  });

  static const List<String> shelfFilters = [
    'All',
    'Reading',
    'Completed',
    'Plan to Read',
    'Downloaded',
  ];

  final VoidCallback onJumpToBrowseSearch;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  String _selectedShelf = 'All';
  List<CanonicalSeriesGroup> _popularGroups = const [];
  bool _loadingDiscovery = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadDiscovery);
  }

  Future<void> _loadDiscovery() async {
    setState(() => _loadingDiscovery = true);
    try {
      final sources = await ref.read(activeSourcesProvider.future);
      final formatPrefs = ref.read(komicoManagerProvider).preferences.formats;
      final aggregated = await ref.read(fetcherEngineProvider).fetchAggregatedPopular(
            sources: sources,
            formatPrefs: formatPrefs,
          );
      if (mounted) setState(() => _popularGroups = aggregated);
    } finally {
      if (mounted) setState(() => _loadingDiscovery = false);
    }
  }

  Future<void> _resumeReading(HistoryItem item) async {
    try {
      final sources = await ref.read(activeSourcesProvider.future);
      if (!mounted) return;
      final source = sources.where((s) => s.id == item.sourceId).firstOrNull;
      if (source == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Install or enable the source extension to resume this chapter.')),
        );
        return;
      }

      List<ChapterItem> chapters;
      try {
        chapters = await source.getChapters(item.seriesUrl);
      } on CloudflareChallengeSignal catch (cf) {
        if (!mounted) return;
        final solved = await CloudflareWebViewDialog.solve(
          context,
          targetUrl: cf.targetUrl,
          mihonBridge: ref.read(mihonBridgeProvider),
        );
        if (!solved || !mounted) return;
        chapters = await source.getChapters(item.seriesUrl);
      }
      if (!mounted) return;

      final chapterIdx = chapters.indexWhere((c) => c.chapterUrl == item.chapterUrl);
      final effectiveChapters = chapters.isNotEmpty
          ? chapters
          : [
              ChapterItem(
                chapterUrl: item.chapterUrl,
                name: item.chapterTitle.isNotEmpty ? item.chapterTitle : 'Chapter ${item.chapterNumber}',
                chapterNumber: item.chapterNumber,
              ),
            ];
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => KomicoReaderScreen(
            source: source,
            canonicalId: item.canonicalId,
            seriesTitle: item.seriesTitle,
            seriesUrl: item.seriesUrl,
            coverUrl: item.coverUrl,
            chapters: effectiveChapters,
            initialChapterIndex: chapterIdx >= 0 ? chapterIdx : 0,
            initialPageIndex: item.pageIndex,
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not resume reading: $e')),
        );
      }
    }
  }

  Future<void> _openLibraryEntry(LibraryEntry entry) async {
    final sources = await ref.read(activeSourcesProvider.future);
    final source = sources.where((s) => s.id == entry.sourceId).firstOrNull;
    if (!mounted) return;
    if (source == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Install or enable the source extension to open this title.')),
      );
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SeriesDetailScreen(
          source: source,
          canonicalId: entry.canonicalId,
          seriesUrl: entry.seriesUrl,
          initialTitle: entry.title,
          initialCoverUrl: entry.coverUrl,
        ),
      ),
    );
  }

  Future<void> _openCanonicalGroup(CanonicalSeriesGroup group) async {
    if (group.sources.isEmpty) return;
    final candidate = group.sources.first;
    final sources = await ref.read(activeSourcesProvider.future);
    final source = sources.where((s) => s.id == candidate.sourceId).firstOrNull;
    if (!mounted) return;
    if (source == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Install or enable the source extension to open this title.')),
      );
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SeriesDetailScreen(
          source: source,
          canonicalId: group.canonicalId,
          seriesUrl: candidate.seriesUrl,
          initialTitle: group.title,
          initialCoverUrl: group.coverUrl,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<List<ExtensionSource>>>(activeSourcesProvider, (prev, next) {
      if (prev?.valueOrNull?.length != next.valueOrNull?.length && next.hasValue) {
        _loadDiscovery();
      }
    });
    ref.listen<Map<ContentFormat, FormatPreference>>(
      komicoManagerProvider.select((s) => s.preferences.formats),
      (prev, next) {
        if (prev != null && prev != next) {
          _loadDiscovery();
        }
      },
    );

    final appState = ref.watch(komicoManagerProvider);
    final prefs = appState.preferences;
    final uiScale = prefs.uiScale;
    final spacing = KomicoSpacing(uiScale);
    final accent = Color(prefs.accentColorValue);

    final filteredLibrary = appState.library.where((entry) {
      if (_selectedShelf == 'All') return true;
      if (_selectedShelf == 'Downloaded') return entry.isDownloaded;
      return entry.shelf == _selectedShelf;
    }).toList();

    // Recommendations strictly prioritize Liked & include Neutral, never Disliked.
    final recommendations = _popularGroups.where((g) {
      final pref = prefs.formats[g.format] ?? FormatPreference.neutral;
      return pref != FormatPreference.dislike;
    }).toList();

    final screenWidth = MediaQuery.of(context).size.width;
    final popularCrossAxisCount = screenWidth >= 720 ? 3 : 2;

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _loadDiscovery,
        color: accent,
        child: CustomScrollView(
          slivers: [
            // Minimal collapsible header with ONLY a single Search icon on the right.
            SliverAppBar(
              floating: true,
              snap: true,
              backgroundColor: Colors.transparent,
              elevation: 0,
              toolbarHeight: 64,
              titleSpacing: spacing.horizontalPadding,
              title: Text(
                appState.profile?.nickname.isNotEmpty == true
                    ? 'Hi, ${appState.profile!.nickname}'
                    : 'Komico',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              actions: [
                Padding(
                  padding: EdgeInsets.only(right: spacing.horizontalPadding - 8),
                  child: IconButton(
                    tooltip: 'Global Search',
                    iconSize: 26 * uiScale,
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                    icon: const Icon(Icons.search_rounded),
                    onPressed: widget.onJumpToBrowseSearch,
                  ),
                ),
              ],
            ),

            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: spacing.horizontalPadding),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  // 1. Continue Reading Card
                  if (prefs.showContinueReading && appState.continueReading != null) ...[
                    _ContinueReadingCard(
                      item: appState.continueReading!,
                      accent: accent,
                      blurSigma: prefs.glassBlurSigma,
                      onResume: () => _resumeReading(appState.continueReading!),
                    ),
                    SizedBox(height: spacing.sectionGap),
                  ],

                  // 2. Library Section
                  if (prefs.showLibraryOnHome) ...[
                    Row(
                      children: [
                        Text('Library', style: Theme.of(context).textTheme.titleLarge),
                        const Spacer(),
                        TextButton(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => FullLibraryScreen(
                                initialShelf: _selectedShelf,
                                onOpenEntry: _openLibraryEntry,
                              ),
                            ),
                          ),
                          child: Text('View All', style: TextStyle(color: accent, fontWeight: FontWeight.w700)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 48,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: HomeScreen.shelfFilters.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (context, idx) {
                          final shelf = HomeScreen.shelfFilters[idx];
                          final selected = shelf == _selectedShelf;
                          return ChoiceChip(
                            label: Text(shelf),
                            selected: selected,
                            selectedColor: accent.withValues(alpha: 0.28),
                            side: BorderSide(
                              color: selected ? accent : KomicoPalette.glassBorder(),
                            ),
                            onSelected: (_) => setState(() => _selectedShelf = shelf),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (filteredLibrary.isEmpty)
                      GlassPanel(
                        blurSigma: prefs.glassBlurSigma,
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          'Your $_selectedShelf shelf is empty. Explore Browse to add titles or import local archives.',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      )
                    else
                      SizedBox(
                        height: 224 * uiScale,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: filteredLibrary.take(10).length,
                          separatorBuilder: (_, __) => const SizedBox(width: 14),
                          itemBuilder: (context, idx) {
                            final entry = filteredLibrary[idx];
                            return _SeriesPosterCard(
                              title: entry.title,
                              subtitle: entry.shelf,
                              coverUrl: entry.coverUrl,
                              width: 132 * uiScale,
                              onTap: () => _openLibraryEntry(entry),
                            );
                          },
                        ),
                      ),
                    SizedBox(height: spacing.sectionGap),
                  ],

                  // 3. Recommendations Carousel
                  if (prefs.showRecommendations) ...[
                    Text('Recommendations', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 12),
                    if (_loadingDiscovery && recommendations.isEmpty)
                      const SizedBox(height: 140, child: Center(child: CircularProgressIndicator()))
                    else if (recommendations.isEmpty)
                      GlassPanel(
                        blurSigma: prefs.glassBlurSigma,
                        padding: const EdgeInsets.all(18),
                        child: Text(
                          'Enable an extension in Browse to receive format-matched recommendations.',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      )
                    else
                      SizedBox(
                        height: 224 * uiScale,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: recommendations.take(12).length,
                          separatorBuilder: (_, __) => const SizedBox(width: 14),
                          itemBuilder: (context, idx) {
                            final group = recommendations[idx];
                            return _SeriesPosterCard(
                              title: group.title,
                              subtitle: group.format.displayName,
                              coverUrl: group.coverUrl,
                              width: 132 * uiScale,
                              onTap: () => _openCanonicalGroup(group),
                            );
                          },
                        ),
                      ),
                    SizedBox(height: spacing.sectionGap),
                  ],

                  // 4. Popular Grid Header
                  if (prefs.showPopular && _popularGroups.isNotEmpty) ...[
                    Text('Popular', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 12),
                  ],
                ]),
              ),
            ),

            if (prefs.showPopular && _popularGroups.isNotEmpty)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  spacing.horizontalPadding,
                  0,
                  spacing.horizontalPadding,
                  112,
                ),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: popularCrossAxisCount,
                    childAspectRatio: 0.66,
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 18,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final group = _popularGroups[index];
                      return _SeriesPosterCard(
                        title: group.title,
                        subtitle: '${group.format.displayName} • ${group.sources.length} src',
                        coverUrl: group.coverUrl,
                        onTap: () => _openCanonicalGroup(group),
                      );
                    },
                    childCount: _popularGroups.length,
                  ),
                ),
              )
            else
              const SliverToBoxAdapter(child: SizedBox(height: 112)),
          ],
        ),
      ),
    );
  }
}

class _ContinueReadingCard extends StatelessWidget {
  const _ContinueReadingCard({
    required this.item,
    required this.accent,
    required this.blurSigma,
    required this.onResume,
  });

  final HistoryItem item;
  final Color accent;
  final double blurSigma;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      blurSigma: blurSigma,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: 76,
              height: 110,
              child: item.coverUrl != null && item.coverUrl!.startsWith('http')
                  ? CachedNetworkImage(imageUrl: item.coverUrl!, fit: BoxFit.cover)
                  : Container(
                      color: Colors.white10,
                      child: const Icon(Icons.menu_book_rounded, size: 32),
                    ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'CONTINUE READING',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  item.seriesTitle.isNotEmpty ? item.seriesTitle : 'Recent Chapter',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  'Chapter ${item.chapterNumber.toStringAsFixed(item.chapterNumber.truncateToDouble() == item.chapterNumber ? 0 : 1)} • Page ${item.pageIndex + 1}/${item.totalPages}',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: item.progress,
                    minHeight: 6,
                    color: accent,
                    backgroundColor: Colors.white12,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 48,
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: accent),
                    onPressed: onResume,
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Resume'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SeriesPosterCard extends StatelessWidget {
  const _SeriesPosterCard({
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.coverUrl,
    this.width,
  });

  final String title;
  final String subtitle;
  final String? coverUrl;
  final double? width;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final card = GlassPanel(
      padding: EdgeInsets.zero,
      borderRadius: 16,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: coverUrl != null && coverUrl!.startsWith('http')
                ? CachedNetworkImage(imageUrl: coverUrl!, fit: BoxFit.cover)
                : Container(
                    color: Colors.white10,
                    child: const Icon(Icons.auto_stories_rounded, size: 32),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 13.5),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 11.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    if (width == null) return card;
    return SizedBox(width: width, child: card);
  }
}

class FullLibraryScreen extends ConsumerStatefulWidget {
  const FullLibraryScreen({
    super.key,
    required this.initialShelf,
    required this.onOpenEntry,
  });

  final String initialShelf;
  final Future<void> Function(LibraryEntry entry) onOpenEntry;

  @override
  ConsumerState<FullLibraryScreen> createState() => _FullLibraryScreenState();
}

class _FullLibraryScreenState extends ConsumerState<FullLibraryScreen> {
  late String _shelf = widget.initialShelf;

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(komicoManagerProvider.select((s) => s.library));
    final items = library.where((e) {
      if (_shelf == 'All') return true;
      if (_shelf == 'Downloaded') return e.isDownloaded;
      return e.shelf == _shelf;
    }).toList();

    return Scaffold(
      backgroundColor: KomicoPalette.canvas,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text('Library'),
      ),
      body: Column(
        children: [
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              children: HomeScreen.shelfFilters.map((s) {
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(s),
                    selected: _shelf == s,
                    onSelected: (_) => setState(() => _shelf = s),
                  ),
                );
              }).toList(),
            ),
          ),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: GlassPanel(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          'No titles in your $_shelf shelf yet.',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.all(20),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      childAspectRatio: 0.66,
                      crossAxisSpacing: 16,
                      mainAxisSpacing: 18,
                    ),
                    itemCount: items.length,
                    itemBuilder: (_, i) {
                      final entry = items[i];
                      return _SeriesPosterCard(
                        title: entry.title,
                        subtitle: entry.shelf,
                        coverUrl: entry.coverUrl,
                        onTap: () => widget.onOpenEntry(entry),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
