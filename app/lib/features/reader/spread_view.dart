import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/extensions/content_source.dart';
import '../../core/theme/color_tokens.dart';
import 'reader_engine.dart';

/// Paged LTR, RTL, and Landscape Double-Page Spread viewer (Section 6.1).
class PagedSpreadView extends StatelessWidget {
  final List<ReaderPage> pages;
  final PageController pageController;
  final bool reverseRtl;
  final bool doublePageSpread;
  final ValueChanged<int> onPageChanged;
  final Widget endOfChapterCard;

  const PagedSpreadView({
    super.key,
    required this.pages,
    required this.pageController,
    required this.reverseRtl,
    required this.doublePageSpread,
    required this.onPageChanged,
    required this.endOfChapterCard,
  });

  @override
  Widget build(BuildContext context) {
    final dims = pages
        .map((p) => PageDimensions(p.width ?? 1000, p.height ?? 1450))
        .toList();
    final spreads = doublePageSpread
        ? KomaraReaderEngine.buildSpreadPairs(dims)
        : List.generate(pages.length, (i) => [i]);

    return PageView.builder(
      controller: pageController,
      reverse: reverseRtl,
      onPageChanged: (spreadIdx) {
        if (spreadIdx < spreads.length) {
          onPageChanged(spreads[spreadIdx].first);
        }
      },
      itemCount: spreads.length + 1,
      itemBuilder: (context, index) {
        if (index == spreads.length) {
          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: endOfChapterCard,
            ),
          );
        }
        final pair = spreads[index];
        final ordered = (reverseRtl && pair.length == 2) ? [pair[1], pair[0]] : pair;

        return InteractiveViewer(
          minScale: 1.0,
          maxScale: 4.0,
          child: Center(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: ordered.map((pageIdx) {
                final page = pages[pageIdx];
                return Expanded(child: _SinglePagedCanvas(page: page));
              }).toList(),
            ),
          ),
        );
      },
    );
  }
}

class _SinglePagedCanvas extends StatelessWidget {
  final ReaderPage page;
  const _SinglePagedCanvas({required this.page});

  @override
  Widget build(BuildContext context) {
    if (page.memoryBytes != null) {
      return Image.memory(page.memoryBytes!, fit: BoxFit.contain);
    }
    if (page.localFilePath != null) {
      return Image.file(File(page.localFilePath!), fit: BoxFit.contain);
    }
    if (page.imageUrl != null && page.imageUrl!.startsWith('http')) {
      return CachedNetworkImage(
        imageUrl: page.imageUrl!,
        httpHeaders: page.headers,
        fit: BoxFit.contain,
      );
    }
    return Container(
      margin: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: KomaraColors.surfaceObsidianElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: KomaraColors.secondarySlate.withValues(alpha: 0.3)),
      ),
      alignment: Alignment.center,
      child: Text(
        'Page ${page.index + 1}',
        style: Theme.of(context).textTheme.titleLarge,
      ),
    );
  }
}
