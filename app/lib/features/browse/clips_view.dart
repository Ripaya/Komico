import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/database/models.dart';
import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';

/// Optional Clips discovery feed inside Browse (Section 4.2 D & 9.4).
/// Strictly official YouTube 11-char IDs only — zero arbitrary links, zero scraping.
class ClipsView extends ConsumerWidget {
  const ClipsView({super.key});

  static final RegExp _youtubeIdRegex = RegExp(r'^[a-zA-Z0-9_-]{11}$');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final clips = ref.watch(socialClipsProvider);
    final incognito = ref.watch(settingsProvider.select((s) => s.incognitoMode));

    return Scaffold(
      floatingActionButton: incognito
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _openShareClipDialog(context, ref),
              icon: const Icon(Icons.video_call_outlined),
              label: const Text('Share Trailer'),
            ),
      body: clips.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.play_circle_outline_rounded, size: 48),
                    const SizedBox(height: 12),
                    Text('Official PVs & Promo Clips',
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 6),
                    const Text(
                      'Share official YouTube trailers using verified 11-character YouTube video IDs.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
              itemCount: clips.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, idx) {
                final clip = clips[idx];
                return Card(
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () async {
                      if (!_youtubeIdRegex.hasMatch(clip.youtubeId)) return;
                      final uri = Uri.https('www.youtube.com', '/watch', {'v': clip.youtubeId});
                      await launchUrl(uri, mode: LaunchMode.externalApplication);
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Container(
                            width: 88,
                            height: 56,
                            decoration: BoxDecoration(
                              color: KomaraColors.surfaceObsidianContainer,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.play_arrow_rounded,
                                size: 32, color: KomaraColors.primaryVermilion),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(clip.title, style: Theme.of(context).textTheme.titleSmall),
                                const SizedBox(height: 4),
                                Text('@${clip.authorHandle} · YouTube ID: ${clip.youtubeId}',
                                    style: Theme.of(context).textTheme.labelSmall),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }

  Future<void> _openShareClipDialog(BuildContext context, WidgetRef ref) async {
    final titleCtrl = TextEditingController();
    final idCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Share Official YouTube Trailer'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Title')),
            const SizedBox(height: 10),
            TextField(
              controller: idCtrl,
              decoration: const InputDecoration(
                labelText: '11-character YouTube Video ID',
                hintText: 'e.g. dQw4w9WgXcQ',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Post')),
        ],
      ),
    );
    if (ok != true) return;
    final ytId = idCtrl.text.trim();
    if (!_youtubeIdRegex.hasMatch(ytId)) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Invalid YouTube ID: must match ^[a-zA-Z0-9_-]{11}\$')),
        );
      }
      return;
    }
    final handle = ref.read(settingsProvider).sovereignHandle ?? 'reader';
    final clip = SocialClip(
      id: 'clip_${DateTime.now().millisecondsSinceEpoch}',
      workKey: 'al:featured',
      authorHandle: handle,
      youtubeId: ytId,
      title: titleCtrl.text.trim().isEmpty ? 'Official Trailer' : titleCtrl.text.trim(),
      createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
    );
    ref.read(socialClipsProvider.notifier).state = [clip, ...ref.read(socialClipsProvider)];
  }
}
