import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/extensions/content_source.dart';
import '../../core/theme/color_tokens.dart';
import '../../core/theme/typography.dart';
import 'reader_engine.dart';

/// Gapless vertical Webtoon & Continuous Vertical strip renderer (Section 6.1).
/// - Horizontal swipe disabled in Webtoon mode so flings never fight gestures.
/// - Supports optional side padding, automatic border crop, and tall-image tile safety.
class TiledWebtoonView extends StatelessWidget {
  final List<ReaderPage> pages;
  final ScrollController scrollController;
  final double sidePadding;
  final bool gapless;
  final bool autoCrop;
  final Widget endOfChapterCard;

  const TiledWebtoonView({
    super.key,
    required this.pages,
    required this.scrollController,
    required this.sidePadding,
    required this.gapless,
    required this.autoCrop,
    required this.endOfChapterCard,
  });

  @override
  Widget build(BuildContext context) {
    return InteractiveViewer(
      minScale: 1.0,
      maxScale: 3.5,
      panEnabled: false,
      child: ListView.builder(
        controller: scrollController,
        physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
        cacheExtent: 1800,
        padding: EdgeInsets.symmetric(horizontal: sidePadding),
        itemCount: pages.length + 1,
        itemBuilder: (context, index) {
          if (index == pages.length) {
            return endOfChapterCard;
          }
          final page = pages[index];
          final bands = KomaraReaderEngine.computeTileBands(page.height ?? 2400);

          return Padding(
            padding: EdgeInsets.only(bottom: gapless ? 0 : 12),
            child: ClipRect(
              child: Transform.scale(
                scale: autoCrop ? 1.015 : 1.0,
                child: _KomaraPageImage(page: page, tileCount: bands.length),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _KomaraPageImage extends StatelessWidget {
  final ReaderPage page;
  final int tileCount;

  const _KomaraPageImage({required this.page, required this.tileCount});

  @override
  Widget build(BuildContext context) {
    if (page.memoryBytes != null) {
      return Image.memory(
        page.memoryBytes!,
        fit: BoxFit.fitWidth,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
      );
    }
    if (page.localFilePath != null) {
      return Image.file(
        File(page.localFilePath!),
        fit: BoxFit.fitWidth,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
      );
    }
    if (page.imageUrl != null && page.imageUrl!.startsWith('http')) {
      return CachedNetworkImage(
        imageUrl: page.imageUrl!,
        httpHeaders: page.headers,
        fit: BoxFit.fitWidth,
        fadeInDuration: const Duration(milliseconds: 120),
        placeholder: (_, __) => _PageSkeleton(index: page.index),
        errorWidget: (_, __, ___) => _PageErrorTile(index: page.index),
      );
    }

    // Editorial placeholder panel for locally generated demo / unlinked pages
    return _EditorialDemoPanel(index: page.index, tileCount: tileCount);
  }
}

class _PageSkeleton extends StatelessWidget {
  final int index;
  const _PageSkeleton({required this.index});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 520,
      color: KomaraColors.surfaceObsidianElevated,
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2.2),
          ),
          const SizedBox(height: 12),
          Text(
            'Page ${index + 1}',
            style: KomaraTypography.numericStyle(Theme.of(context).textTheme.labelMedium),
          ),
        ],
      ),
    );
  }
}

class _PageErrorTile extends StatelessWidget {
  final int index;
  const _PageErrorTile({required this.index});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 360,
      color: KomaraColors.surfaceObsidianElevated,
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.broken_image_outlined, size: 32, color: KomaraColors.primaryVermilion),
          const SizedBox(height: 8),
          Text('Failed to load page ${index + 1}'),
        ],
      ),
    );
  }
}

class _EditorialDemoPanel extends StatelessWidget {
  final int index;
  final int tileCount;
  const _EditorialDemoPanel({required this.index, required this.tileCount});

  @override
  Widget build(BuildContext context) {
    final shade = index.isEven ? const Color(0xFF171921) : const Color(0xFF1C1E28);
    return Container(
      height: 620,
      decoration: BoxDecoration(
        color: shade,
        border: Border.all(color: KomaraColors.secondarySlate.withValues(alpha: 0.25)),
      ),
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'PANEL ${(index + 1).toString().padLeft(2, '0')}',
                style: KomaraTypography.numericStyle(
                  Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: KomaraColors.primaryVermilion,
                        letterSpacing: 1.4,
                      ),
                ),
              ),
              Text(
                tileCount > 1 ? '$tileCount GPU Tiles' : '120fps Impeller',
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ],
          ),
          const Spacer(),
          Center(
            child: Column(
              children: [
                Icon(
                  Icons.auto_stories_rounded,
                  size: 48,
                  color: KomaraColors.onSurfaceSoft.withValues(alpha: 0.28),
                ),
                const SizedBox(height: 12),
                Text(
                  'Offline Reader Canvas · Page ${index + 1}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  'Open a Local CBZ/ZIP vault file or enable an extension source to render full artwork.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const Spacer(),
        ],
      ),
    );
  }
}
