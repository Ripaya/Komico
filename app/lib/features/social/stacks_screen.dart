import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/database/models.dart';
import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';
import '../../core/theme/typography.dart';
import '../shared/komara_cover.dart';

/// Curated Recommendation Stacks & 9:16 Shareable Visual PNG Card Exporter (Section 10, Phase 4.1).
class StacksScreen extends ConsumerStatefulWidget {
  final String? stackId;

  const StacksScreen({super.key, this.stackId});

  @override
  ConsumerState<StacksScreen> createState() => _StacksScreenState();
}

class _StacksScreenState extends ConsumerState<StacksScreen> {
  final GlobalKey _posterBoundaryKey = GlobalKey();
  bool _exporting = false;

  Future<void> _exportNineBySixteenPng(SocialStack stack) async {
    setState(() => _exporting = true);
    try {
      final boundary =
          _posterBoundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;
      final dir = await getTemporaryDirectory();
      final outFile = File(p.join(dir.path, 'komara_stack_${stack.id}.png'));
      await outFile.writeAsBytes(byteData.buffer.asUint8List());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Rendered 9:16 PNG card to ${outFile.path}')),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _createStackDialog() async {
    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final works = await ref.read(databaseProvider).getAllWorks(shelfOnly: true);

    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Create Recommendation Stack'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Stack Title')),
            const SizedBox(height: 10),
            TextField(
              controller: descCtrl,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Short Pitch'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Create')),
        ],
      ),
    );
    if (ok != true) return;
    final handle = ref.read(settingsProvider).sovereignHandle ?? 'reader';
    final items = works
        .take(5)
        .map((w) => StackItem(workKey: w.workKey, title: w.displayTitle, coverUrl: w.coverUrl))
        .toList();
    final created = SocialStack(
      id: 'stack_${DateTime.now().millisecondsSinceEpoch}',
      authorHandle: handle,
      title: titleCtrl.text.trim().isEmpty ? 'Top 5 Essential Reads' : titleCtrl.text.trim(),
      description: descCtrl.text.trim(),
      items: items,
      likeCount: 1,
      createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
    );
    ref.read(socialStacksProvider.notifier).state = [created, ...ref.read(socialStacksProvider)];
  }

  @override
  Widget build(BuildContext context) {
    final stacks = ref.watch(socialStacksProvider);
    final selected = widget.stackId != null
        ? stacks.where((s) => s.id == widget.stackId).firstOrNull
        : stacks.firstOrNull;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Recommendation Stacks'),
        actions: [
          if (selected != null)
            IconButton(
              tooltip: 'Export 9:16 Share Card PNG',
              icon: _exporting
                  ? const SizedBox(
                      width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.ios_share_rounded),
              onPressed: _exporting ? null : () => _exportNineBySixteenPng(selected),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _createStackDialog,
        icon: const Icon(Icons.add_rounded),
        label: const Text('New Stack'),
      ),
      body: selected == null
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Create your first Recommendation Stack to generate a 9:16 editorial story card.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
              children: [
                // 9:16 Exportable Editorial Story Card
                Center(
                  child: RepaintBoundary(
                    key: _posterBoundaryKey,
                    child: AspectRatio(
                      aspectRatio: 9 / 16,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 360),
                        decoration: BoxDecoration(
                          color: KomaraColors.surfaceObsidian,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: KomaraColors.primaryVermilion.withValues(alpha: 0.45),
                            width: 1.5,
                          ),
                        ),
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'KOMARA STACK',
                                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                        color: KomaraColors.primaryVermilion,
                                        letterSpacing: 1.5,
                                      ),
                                ),
                                Text(
                                  '@${selected.authorHandle}',
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(selected.title, style: Theme.of(context).textTheme.displayMedium),
                            if (selected.description.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(selected.description,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall),
                            ],
                            const SizedBox(height: 16),
                            Expanded(
                              child: ListView.separated(
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: selected.items.take(5).length,
                                separatorBuilder: (_, __) => const SizedBox(height: 8),
                                itemBuilder: (_, idx) {
                                  final item = selected.items[idx];
                                  return Row(
                                    children: [
                                      Text(
                                        '0${idx + 1}',
                                        style: KomaraTypography.numericStyle(
                                          Theme.of(context).textTheme.titleMedium?.copyWith(
                                                color: KomaraColors.primaryVermilion,
                                              ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(6),
                                        child: SizedBox(
                                          width: 34,
                                          height: 48,
                                          child: KomaraCoverImage(
                                            coverUrl: item.coverUrl,
                                            title: item.title,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          item.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context).textTheme.titleSmall,
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            ),
                            const Divider(),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Made with Komara',
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                                Text(
                                  'komara://stack/${selected.id}',
                                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                        color: KomaraColors.tertiaryAmber,
                                      ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
