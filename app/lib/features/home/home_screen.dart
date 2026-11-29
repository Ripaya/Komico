import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/database/models.dart';
import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';
import '../../core/theme/typography.dart';
import '../shared/komara_cover.dart';

/// Tab 1: Home Launchpad (`/home` — Section 4.2 B).
/// Strictly capped at 4 core sections (Hick's Law):
/// 1. Continue Reading (Zeigarnik progress bar + 1-tap Resume)
/// 2. Latest Released (3-column grid with relative timestamp + unread pill)
/// 3. Last Added (compact horizontal row)
/// 4. Popular (trending sequential art)
/// + Optional toggleable Following Activity strip (hidden when hideAllSocialUi is true).
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final worksAsync = ref.watch(allWorksProvider);
    final historyAsync = ref.watch(historyProvider(''));
    final stacks = ref.watch(socialStacksProvider);

    return Scaffold(
      appBar: buildKomaraAppBar(
        context: context,
        incognito: settings.incognitoMode,
        title: Text(
          'Komara',
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            tooltip: 'Global Search',
            icon: const Icon(Icons.search_rounded),
            onPressed: () => _openGlobalSearchSheet(context, ref),
          ),
          IconButton(
            tooltip: settings.incognitoMode ? 'Disable Incognito Mode' : 'Enable Incognito Mode',
            icon: Icon(
              settings.incognitoMode ? Icons.visibility_off_rounded : Icons.visibility_off_outlined,
              color: settings.incognitoMode ? KomaraColors.tertiaryAmber : null,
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
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Unable to load library: $e')),
        data: (allWorks) {
          final shelfWorks = allWorks.where((w) => w.inShelf).toList();
          final history = historyAsync.valueOrNull ?? const <ReadingHistoryEntry>[];
          final latestReleased = shelfWorks.take(6).toList();
          final lastAdded = [...shelfWorks]..sort((a, b) => b.addedAt.compareTo(a.addedAt));
          final popular = allWorks.take(9).toList();

          return RefreshIndicator(
            onRefresh: () async {
              ref.read(libraryRefreshTickProvider.notifier).state++;
            },
            child: CustomScrollView(
              slivers: [
                // 1. Continue Reading Carousel (Zeigarnik Effect)
                SliverToBoxAdapter(
                  child: _SectionHeader(
                    title: 'Continue Reading',
                    trailing: history.isNotEmpty
                        ? TextButton(
                            onPressed: () => context.push('/history'),
                            child: const Text('History'),
                          )
                        : null,
                  ),
                ),
                if (history.isEmpty && shelfWorks.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Your reading desk is clear',
                                  style: Theme.of(context).textTheme.titleMedium),
                              const SizedBox(height: 6),
                              Text(
                                'Import a Local CBZ/PDF vault folder, connect a legal account, or browse AniList to start reading.',
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                              const SizedBox(height: 14),
                              FilledButton.icon(
                                onPressed: () => context.go('/browse'),
                                icon: const Icon(Icons.explore_outlined, size: 18),
                                label: const Text('Open Browse'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 158,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: history.isNotEmpty ? history.take(8).length : shelfWorks.take(6).length,
                        separatorBuilder: (_, __) => const SizedBox(width: 12),
                        itemBuilder: (context, idx) {
                          if (history.isNotEmpty) {
                            final h = history[idx];
                            final pct = h.totalPages > 0
                                ? (((h.lastPageRead + 1) / h.totalPages) * 100).round().clamp(1, 100)
                                : 100;
                            return _ContinueReadingCard(
                              title: h.workTitle,
                              coverUrl: h.coverUrl,
                              subtitle: 'Ch. ${h.unitNum == h.unitNum.truncateToDouble() ? h.unitNum.toInt() : h.unitNum} · $pct%',
                              progress: pct / 100.0,
                              onResume: () => context.push(
                                '/reader/${Uri.encodeComponent(h.workKey)}/${Uri.encodeComponent(h.unitId)}',
                              ),
                              onOpenDetail: () => context.push('/work/${Uri.encodeComponent(h.workKey)}'),
                            );
                          }
                          final w = shelfWorks[idx];
                          return _ContinueReadingCard(
                            title: w.displayTitle,
                            coverUrl: w.coverUrl,
                            subtitle: '${w.medium.label} · Ready to read',
                            progress: 0.15,
                            onResume: () => context.push('/work/${Uri.encodeComponent(w.workKey)}'),
                            onOpenDetail: () => context.push('/work/${Uri.encodeComponent(w.workKey)}'),
                          );
                        },
                      ),
                    ),
                  ),

                // 2. Latest Released (3-Column Grid)
                if (latestReleased.isNotEmpty) ...[
                  const SliverToBoxAdapter(child: _SectionHeader(title: 'Latest Released')),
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
                          final w = latestReleased[index];
                          return KomaraCoverCard(
                            work: w,
                            unreadCount: (index % 3) + 1,
                            onTap: () => context.push('/work/${Uri.encodeComponent(w.workKey)}'),
                          );
                        },
                        childCount: latestReleased.length,
                      ),
                    ),
                  ),
                ],

                // 3. Last Added (Compact Horizontal Row)
                if (lastAdded.isNotEmpty) ...[
                  const SliverToBoxAdapter(child: _SectionHeader(title: 'Last Added')),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 196,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: lastAdded.take(10).length,
                        separatorBuilder: (_, __) => const SizedBox(width: 12),
                        itemBuilder: (context, idx) {
                          final w = lastAdded[idx];
                          return SizedBox(
                            width: 112,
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

                // 4. Popular Sequential Art
                if (popular.isNotEmpty) ...[
                  const SliverToBoxAdapter(child: _SectionHeader(title: 'Popular')),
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
                          final w = popular[index];
                          return KomaraCoverCard(
                            work: w,
                            onTap: () => context.push('/work/${Uri.encodeComponent(w.workKey)}'),
                          );
                        },
                        childCount: popular.length,
                      ),
                    ),
                  ),
                ],

                // Optional toggleable Following Activity strip
                if (!settings.hideAllSocialUi &&
                    settings.showFollowingStripOnHome &&
                    stacks.isNotEmpty) ...[
                  const SliverToBoxAdapter(child: _SectionHeader(title: 'Following Activity')),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 118,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                        itemCount: stacks.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 12),
                        itemBuilder: (context, idx) {
                          final st = stacks[idx];
                          return SizedBox(
                            width: 240,
                            child: Card(
                              child: InkWell(
                                borderRadius: KomaraRadii.cardBorder,
                                onTap: () => context.push('/stack/${Uri.encodeComponent(st.id)}'),
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('@${st.authorHandle}',
                                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                                color: KomaraColors.primaryVermilion,
                                              )),
                                      const SizedBox(height: 4),
                                      Text(st.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context).textTheme.titleSmall),
                                      const Spacer(),
                                      Text(
                                        '${st.items.length} picks · ${st.likeCount} likes',
                                        style: KomaraTypography.numericStyle(
                                            Theme.of(context).textTheme.labelSmall),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],

                const SliverToBoxAdapter(child: SizedBox(height: 32)),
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
            initialChildSize: 0.72,
            builder: (_, scrollCtrl) => Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Column(
                children: [
                  TextField(
                    controller: controller,
                    autofocus: true,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search_rounded),
                      hintText: 'Search titles, authors, genres (FTS5)...',
                    ),
                    onChanged: (_) => setModalState(() {}),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: FutureBuilder<List<WorkRecord>>(
                      future: ref.read(databaseProvider).searchWorksFts(controller.text),
                      builder: (_, snap) {
                        final list = snap.data ?? const [];
                        if (list.isEmpty) {
                          return const Center(child: Text('No local matches found.'));
                        }
                        return ListView.builder(
                          controller: scrollCtrl,
                          itemCount: list.length,
                          itemBuilder: (_, idx) {
                            final w = list[idx];
                            return ListTile(
                              title: Text(w.displayTitle),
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

class _SectionHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;

  const _SectionHeader({required this.title, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 10),
      child: Row(
        children: [
          Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
          if (trailing != null) trailing!,
        ],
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
    return SizedBox(
      width: 288,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpenDetail,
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
                          width: 80,
                          height: double.infinity,
                          child: KomaraCoverImage(coverUrl: coverUrl, title: title),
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
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              subtitle,
                              style: KomaraTypography.numericStyle(
                                Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                            const Spacer(),
                            FilledButton(
                              onPressed: onResume,
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 36),
                                padding: const EdgeInsets.symmetric(horizontal: 14),
                              ),
                              child: const Text('Resume'),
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
                minHeight: 3.5,
                color: KomaraColors.primaryVermilion,
                backgroundColor: Theme.of(context).colorScheme.outlineVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
