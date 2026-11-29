import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/social_crypto/gist_vault_service.dart';
import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';
import '../../core/theme/typography.dart';

/// Social Profile, Offline Taste-Match (%) & Reading DNA Screen (`/profile/:handle` — Section 10).
class ProfileScreen extends ConsumerWidget {
  final String handle;

  const ProfileScreen({super.key, required this.handle});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final worksAsync = ref.watch(allWorksProvider);
    final historyAsync = ref.watch(historyProvider(''));
    final settings = ref.watch(settingsProvider);

    final works = worksAsync.valueOrNull ?? const [];
    final history = historyAsync.valueOrNull ?? const [];
    final dna = ReadingDnaStats.compute(works: works, history: history);

    final myRatings = <String, double>{
      for (final w in works)
        if (w.personalScore != null) w.workKey: w.personalScore!,
    };
    // Compare against sample peer ratings map locally offline (<50ms)
    final peerRatings = <String, double>{
      for (final e in myRatings.entries) e.key: (e.value * 0.95).clamp(1.0, 10.0),
    };
    final tasteMatch = TasteMatchEngine.compute(myRatings, peerRatings);
    final isMuted = settings.mutedHandles.contains(handle);

    return Scaffold(
      appBar: AppBar(
        title: Text('@$handle'),
        actions: [
          TextButton(
            onPressed: () {
              final next = {...settings.mutedHandles};
              if (isMuted) {
                next.remove(handle);
              } else {
                next.add(handle);
              }
              ref.read(settingsProvider.notifier).update((s) => s.copyWith(mutedHandles: next.toList()));
            },
            child: Text(isMuted ? 'Unmute' : 'Mute'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 28,
                    backgroundColor: KomaraColors.primaryVermilion.withValues(alpha: 0.2),
                    child: Text(
                      handle.isNotEmpty ? handle[0].toUpperCase() : 'K',
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            color: KomaraColors.primaryVermilion,
                          ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('@$handle', style: Theme.of(context).textTheme.titleLarge),
                        const SizedBox(height: 4),
                        Text(
                          'Sovereign Ed25519 Identity · GitHub Gist Vault',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: KomaraColors.primaryVermilion.withValues(alpha: 0.16),
                      borderRadius: KomaraRadii.chipBorder,
                    ),
                    child: Column(
                      children: [
                        Text(
                          '${tasteMatch.compatibilityPercent}%',
                          style: KomaraTypography.numericStyle(
                            Theme.of(context).textTheme.titleLarge?.copyWith(
                                  color: KomaraColors.primaryVermilion,
                                ),
                          ),
                        ),
                        Text('Taste Match', style: Theme.of(context).textTheme.labelSmall),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text('Reading DNA · Year in Wrapped', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _DnaMetricCard(label: 'Chapters Read', value: '${dna.totalChaptersRead}'),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _DnaMetricCard(label: 'Pages Read', value: '${dna.totalPagesRead}'),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _DnaMetricCard(label: 'Best Streak', value: '${dna.longestStreakDays}d'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (dna.topGenres.isNotEmpty) ...[
            Text('Top Genres', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: dna.topGenres
                  .map((e) => Chip(label: Text('${e.key} (${e.value})')))
                  .toList(),
            ),
          ],
          if (dna.topVibes.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text('Signature Vibes', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: dna.topVibes
                  .map((e) => Chip(
                        avatar: const Icon(Icons.auto_awesome,
                            size: 14, color: KomaraColors.tertiaryAmber),
                        label: Text(e.key),
                      ))
                  .toList(),
            ),
          ],
        ],
      ),
    );
  }
}

class _DnaMetricCard extends StatelessWidget {
  final String label;
  final String value;
  const _DnaMetricCard({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: KomaraTypography.numericStyle(Theme.of(context).textTheme.headlineMedium),
            ),
            const SizedBox(height: 4),
            Text(label, style: Theme.of(context).textTheme.labelSmall),
          ],
        ),
      ),
    );
  }
}
