import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/database/models.dart';
import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';
import '../../core/theme/komara_motion.dart';
import '../../core/theme/typography.dart';
import '../shared/komara_components.dart';
import '../shared/komara_cover.dart';

/// Tab 1: Home Launchpad (`/home` — Section 4.2 B).
/// Strictly capped at 4 visually distinct, non-repetitive editorial sections (Hick's Law):
/// 1. Continue Reading — horizontal progress hero carousel (Zeigarnik Effect)
/// 2. Latest Released — sleek grouped update rows with relative time
/// 3. Last Added — geometric 3-column cover grid
/// 4. Popular — horizontal showcase rail
/// + Optional Following Activity strip when enabled.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  String _relativeTime(int epochMs) {
    final diff = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(epochMs));
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inHours < 1) return '${diff.inMinutes}m ago';
    if (diff.inDays < 1) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${(diff.inDays / 7).floor()}w ago';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final incognito = ref.watch(settingsProvider.select((s) => s.incognitoMode));
    final hideSocial = ref.watch(settingsProvider.select((s) => s.hideAllSocialUi));
    final showFollowing = ref.watch(settingsProvider.select((s) => s.showFollowingStripOnHome));
    final worksAsync = ref.watch(allWorksProvider);
    final historyAsync = ref.watch(historyProvider(''));
    final stacks = ref.watch(socialStacksProvider);

    return Scaffold(
      appBar: buildKomaraAppBar(
        context: context,
        incognito: incognito,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const KomaraBrandMark(size: 26),
            const SizedBox(width: 10),
            Text(
              'Komara',
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                  ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Global Search',
            icon: const Icon(Icons.search_rounded),
            onPressed: () => _openGlobalSearchSheet(context, ref),
          ),
          IconButton(
            tooltip: incognito ? 'Disable Incognito Mode' : 'Enable Incognito Mode',
            icon: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: Icon(
                incognito ? Icons.visibility_off_rounded : Icons.visibility_off_outlined,
                key: ValueKey(incognito),
                color: incognito ? KomaraColors.tertiaryAmber : null,
              ),
            ),
            onPressed: () async {
              await ref.read(settingsProvider.notifier).toggleIncognito();
              HapticFeedback.lightImpact();
            },
          ),
          IconButton(
            tooltip: 'Reading History',
            icon: const Icon(Icons.history_rounded),
            onPressed: () => context.push('/history'),
          ),
        ],
      ),
      body: worksAsync.when(
        loading: () => const Center(child: CircularProgressIndicator(strokeWidth: 2.2)),
        error: (e, _) => KomaraEmptyState(
          icon: Icons.error_outline_rounded,
          title: 'Unable to load library',
          message: '$e',
        ),
        data: (allWorks) {
          final shelfWorks = allWorks.where((w) => w.inShelf).toList();
          final history = historyAsync.valueOrNull ?? const <ReadingHistoryEntry>[];

          if (history.isEmpty && allWorks.isEmpty) {
            return KomaraEmptyState(
              icon: Icons.auto_stories_outlined,
              title: 'Your reading desk is clear',
              message: 'Add a local CBZ/PDF folder, sign into a legal account, or browse titles to begin.',
              actionLabel: 'Explore Browse',
              onAction: () => context.go('/browse'),
            );
          }

          final latestReleased = ([...shelfWorks]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt)))
              .take(4)
              .toList();
          final lastAdded = ([...shelfWorks]..sort((a, b) => b.addedAt.compareTo(a.addedAt)))
              .take(6)
              .toList();
          final popular = allWorks.take(10).toList();

          return RefreshIndicator(
            onRefresh: () async {
              HapticFeedback.lightImpact();
              ref.read(libraryRefreshTickProvider.notifier).state++;
            },
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
              slivers: [
                // 1. Continue Reading Carousel (Zeigarnik Effect)
                if (history.isNotEmpty || shelfWorks.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: KomaraSectionHeader(
                      title: 'Continue Reading',
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                      trailing: history.isNotEmpty
                          ? TextButton(
                              onPressed: () => context.push('/history'),
                              child: const Text('History'),
                            )
                          : null,
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 152,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: history.isNotEmpty
                            ? history.take(8).length
                            : shelfWorks.take(6).length,
                        separatorBuilder: (_, __) => const SizedBox(width: 12),
                        itemBuilder: (context, idx) {
                          if (history.isNotEmpty) {
                            final h = history[idx];
                            final pct = h.totalPages > 0
                                ? (((h.lastPageRead + 1) / h.totalPages) * 100)
                                    .round()
                                    .clamp(1, 100)
                                : 100;
                            final ch = h.unitNum == h.unitNum.truncateToDouble()
                                ? h.unitNum.toInt()
                                : h.unitNum;
                            return _ContinueReadingCard(
                              title: h.workTitle,
                              coverUrl: h.coverUrl,
                              subtitle: 'Ch. $ch · $pct%',
                              progress: pct / 100.0,
                              onResume: () => context.push(
                                '/reader/${Uri.encodeComponent(h.workKey)}/${Uri.encodeComponent(h.unitId)}',
                              ),
                              onOpenDetail: () =>
                                  context.push('/work/${Uri.encodeComponent(h.workKey)}'),
                            );
                          }
                          final w = shelfWorks[idx];
                          return _ContinueReadingCard(
                            title: w.displayTitle,
                            coverUrl: w.coverUrl,
                            subtitle: '${w.medium.label} · Ready',
                            progress: 0.08,
                            onResume: () =>
                                context.push('/work/${Uri.encodeComponent(w.workKey)}'),
                            onOpenDetail: () =>
                                context.push('/work/${Uri.encodeComponent(w.workKey)}'),
                          );
                        },
                      ),
                    ),
                  ),
                ],

                // 2. Latest Released — distinct sleek grouped editorial rows (non-repetitive)
                if (latestReleased.isNotEmpty) ...[
                  const SliverToBoxAdapter(
                    child: KomaraSectionHeader(title: 'Latest Released'),
                  ),
                  SliverToBoxAdapter(
                    child: KomaraGroupedSection(
                      dividerIndent: 72,
                      children: latestReleased.map((w) {
                        return ListTile(
                          leading: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: SizedBox(
                              width: 40,
                              height: 54,
                              child: KomaraCoverImage(
                                coverUrl: w.coverUrl,
                                title: w.displayTitle,
                                medium: w.medium,
                                memCacheWidth: 160,
                              ),
                            ),
                          ),
                          title: Text(w.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(
                            '${w.medium.label} · ${w.status}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Text(
                            _relativeTime(w.updatedAt),
                            style: KomaraTypography.numericStyle(
                              Theme.of(context).textTheme.labelSmall,
                            ),
                          ),
                          onTap: () => context.push('/work/${Uri.encodeComponent(w.workKey)}'),
                        );
                      }).toList(),
                    ),
                  ),
                ],

                // 3. Last Added — geometric 3-column cover grid
                if (lastAdded.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: KomaraSectionHeader(
                      title: 'Last Added',
                      trailing: TextButton(
                        onPressed: () => context.go('/shelf'),
                        child: const Text('Shelf'),
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: SliverGrid(
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        mainAxisSpacing: 14,
                        crossAxisSpacing: 12,
                        childAspectRatio: 0.56,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final w = lastAdded[index];
                          return KomaraCoverCard(
                            work: w,
                            onTap: () => context.push('/work/${Uri.encodeComponent(w.workKey)}'),
                          );
                        },
                        childCount: lastAdded.length,
                      ),
                    ),
                  ),
                ],

                // 4. Popular — horizontal showcase rail
                if (popular.isNotEmpty) ...[
                  const SliverToBoxAdapter(
                    child: KomaraSectionHeader(title: 'Popular'),
                  ),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 214,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: popular.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 12),
                        itemBuilder: (context, idx) {
                          final w = popular[idx];
                          return SizedBox(
                            width: 118,
                            child: KomaraCoverCard(
                              work: w,
                              onTap: () => context.push('/work/${Uri.encodeComponent(w.workKey)}'),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],

                // Optional toggleable Following Activity strip
                if (!hideSocial && showFollowing && stacks.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: KomaraSectionHeader(
                      title: 'Following Activity',
                      trailing: TextButton(
                        onPressed: () => context.push('/stacks'),
                        child: const Text('Stacks'),
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 112,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: stacks.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 12),
                        itemBuilder: (context, idx) {
                          final st = stacks[idx];
                          final scheme = Theme.of(context).colorScheme;
                          return KomaraPressScale(
                            onTap: () => context.push('/stack/${Uri.encodeComponent(st.id)}'),
                            child: Container(
                              width: 236,
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerLow,
                                borderRadius: KomaraRadii.cardBorder,
                                border: Border.all(
                                  color: scheme.outlineVariant.withValues(alpha: 0.7),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '@${st.authorHandle}',
                                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                          color: scheme.primary,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    st.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context).textTheme.titleSmall,
                                  ),
                                  const Spacer(),
                                  Text(
                                    '${st.items.length} picks · ${st.likeCount} likes',
                                    style: KomaraTypography.numericStyle(
                                      Theme.of(context).textTheme.labelSmall,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],

                const SliverToBoxAdapter(child: SizedBox(height: 28)),
              ],
            ),
          );
        },
      ),
    );
  }

  void _openGlobalSearchSheet(BuildContext context, WidgetRef ref) {
    final controller = TextEditingController();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setModalState) {
          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.75,
            minChildSize: 0.45,
            maxChildSize: 0.92,
            builder: (_, scrollCtrl) => Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Column(
                children: [
                  KomaraSearchField(
                    controller: controller,
                    autofocus: true,
                    hintText: 'Search titles, authors, genres...',
                    onChanged: (_) => setModalState(() {}),
                    trailing: controller.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
                              controller.clear();
                              setModalState(() {});
                            },
                          )
                        : null,
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: FutureBuilder<List<WorkRecord>>(
                      future: ref.read(databaseProvider).searchWorksFts(controller.text),
                      builder: (_, snap) {
                        final list = snap.data ?? const [];
                        if (list.isEmpty) {
                          return const KomaraEmptyState(
                            icon: Icons.search_off_rounded,
                            title: 'No local matches',
                            message: 'Try another title or search online sources in Browse.',
                          );
                        }
                        return ListView.separated(
                          controller: scrollCtrl,
                          itemCount: list.length,
                          separatorBuilder: (_, __) => const Divider(indent: 68),
                          itemBuilder: (_, idx) {
                            final w = list[idx];
                            return ListTile(
                              leading: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: SizedBox(
                                  width: 38,
                                  height: 52,
                                  child: KomaraCoverImage(
                                    coverUrl: w.coverUrl,
                                    title: w.displayTitle,
                                    medium: w.medium,
                                    memCacheWidth: 140,
                                  ),
                                ),
                              ),
                              title: Text(w.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: Text('${w.medium.label} · ${w.displayAuthor}'),
                              onTap: () {
                                Navigator.pop(ctx);
                                context.push('/work/${Uri.encodeComponent(w.workKey)}');
                              },
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ContinueReadingCard extends StatelessWidget {
  final String title;
  final String coverUrl;
  final String subtitle;
  final double progress;
  final VoidCallback onResume;
  final VoidCallback onOpenDetail;

  const _ContinueReadingCard({
    required this.title,
    required this.coverUrl,
    required this.subtitle,
    required this.progress,
    required this.onResume,
    required this.onOpenDetail,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: KomaraPressScale(
        onTap: onOpenDetail,
        child: Container(
          width: 284,
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: KomaraRadii.cardBorder,
            border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.75)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: SizedBox(
                          width: 78,
                          height: double.infinity,
                          child: KomaraCoverImage(
                            coverUrl: coverUrl,
                            title: title,
                            memCacheWidth: 220,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleMedium?.copyWith(height: 1.2),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              subtitle,
                              style: KomaraTypography.numericStyle(
                                Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                            const Spacer(),
                            FilledButton.icon(
                              onPressed: onResume,
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 36),
                                padding: const EdgeInsets.symmetric(horizontal: 14),
                              ),
                              icon: const Icon(Icons.play_arrow_rounded, size: 17),
                              label: const Text('Resume'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              LinearProgressIndicator(
                value: progress.clamp(0.0, 1.0),
                minHeight: 3,
                color: scheme.primary,
                backgroundColor: scheme.outlineVariant.withValues(alpha: 0.4),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
