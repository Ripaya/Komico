import 'package:flutter/material.dart';

import '../../core/database/models.dart';
import '../../core/theme/color_tokens.dart';

enum ReaderTapAction { previous, next, toggleOverlay, none }

class PageDimensions {
  final int width;
  final int height;
  const PageDimensions(this.width, this.height);

  double get aspectRatio => width > 0 ? height / width : 1.0;
  bool get isWideSpread => width > height && height > 0 && (width / height) > 1.25;
}

class TileBand {
  final int index;
  final int topPx;
  final int heightPx;

  const TileBand({required this.index, required this.topPx, required this.heightPx});
}

/// Pure, unit-testable Reader logic (Section 6.1):
/// - Smart Auto-Detection (Tesler's Law)
/// - Tap-Zone Preset Mapping
/// - Tall Webtoon Tiled Slicing (>4096px -> GPU-safe <=2048px tiles)
/// - Smart Page-Edge Background Sampling
/// - Double-Page Spread Pairing
abstract final class KomaraReaderEngine {
  static const int maxGpuTextureHeight = 4096;
  static const int targetTileHeight = 2048;

  /// Automatically chooses the optimal [ReaderMode] unless the user saved a per-series override.
  static ReaderMode detectOptimalMode({
    required WorkMedium medium,
    required List<PageDimensions> firstPages,
    ReaderMode? manualOverride,
    ReaderMode fallback = ReaderMode.webtoon,
    bool smartAutoDetect = true,
  }) {
    if (manualOverride != null) return manualOverride;
    if (!smartAutoDetect) return fallback;

    final sample = firstPages.take(3).toList();
    if (sample.isNotEmpty) {
      final tallCount = sample.where((d) => d.aspectRatio > 2.2).length;
      if (tallCount >= 2 || (sample.length == 1 && sample.first.aspectRatio > 2.2)) {
        return ReaderMode.webtoon;
      }
    }

    return switch (medium) {
      WorkMedium.manhwa || WorkMedium.webtoon => ReaderMode.webtoon,
      WorkMedium.manga => ReaderMode.rtl,
      WorkMedium.westernComic || WorkMedium.indie => ReaderMode.ltr,
    };
  }

  /// Resolves normalized tap coordinates `(nx, ny) in [0..1]` using the active [TapZonePreset].
  static ReaderTapAction resolveTapZone({
    required double nx,
    required double ny,
    required TapZonePreset preset,
    required bool isRtl,
  }) {
    if (preset == TapZonePreset.disabled) {
      return (nx > 0.3 && nx < 0.7 && ny > 0.3 && ny < 0.7)
          ? ReaderTapAction.toggleOverlay
          : ReaderTapAction.none;
    }

    // Center zone always toggles the floating reader HUD.
    if (nx >= 0.32 && nx <= 0.68 && ny >= 0.30 && ny <= 0.70) {
      return ReaderTapAction.toggleOverlay;
    }

    ReaderTapAction orient(bool forward) {
      return forward ? ReaderTapAction.next : ReaderTapAction.previous;
    }

    return switch (preset) {
      TapZonePreset.lShaped => (ny < 0.25 || nx < 0.32) ? orient(isRtl) : orient(!isRtl),
      TapZonePreset.kindlish => nx < 0.25 ? orient(isRtl) : orient(!isRtl),
      TapZonePreset.edge => nx < 0.33
          ? orient(isRtl)
          : (nx > 0.67 ? orient(!isRtl) : ReaderTapAction.toggleOverlay),
      TapZonePreset.leftRightCenter => nx < 0.33
          ? orient(isRtl)
          : (nx > 0.67 ? orient(!isRtl) : ReaderTapAction.toggleOverlay),
      TapZonePreset.disabled => ReaderTapAction.none,
    };
  }

  /// Slices tall Webtoon strips (`height > 4096px`) into GPU-friendly tile bands
  /// to guarantee zero OOM at 120fps on 3 GB RAM devices.
  static List<TileBand> computeTileBands(int imageHeightPx) {
    if (imageHeightPx <= maxGpuTextureHeight) {
      return [TileBand(index: 0, topPx: 0, heightPx: imageHeightPx)];
    }
    final tiles = <TileBand>[];
    var top = 0;
    var idx = 0;
    while (top < imageHeightPx) {
      final remaining = imageHeightPx - top;
      final h = remaining > targetTileHeight ? targetTileHeight : remaining;
      tiles.add(TileBand(index: idx, topPx: top, heightPx: h));
      top += h;
      idx++;
    }
    return tiles;
  }

  /// Smart Page-Edge Background Sampling: blends sampled border pixels with
  /// Obsidian ink so dark-adapted eyes never suffer white margin flashes.
  static Color sampleComfortMarginColor(List<Color> edgePixels, {bool isDarkTheme = true}) {
    if (edgePixels.isEmpty) {
      return isDarkTheme ? KomaraColors.surfaceObsidian : KomaraColors.surfacePaper;
    }
    double r = 0, g = 0, b = 0;
    for (final c in edgePixels) {
      r += c.r;
      g += c.g;
      b += c.b;
    }
    final avg = Color.from(
      alpha: 1.0,
      red: r / edgePixels.length,
      green: g / edgePixels.length,
      blue: b / edgePixels.length,
    );
    if (isDarkTheme && avg.computeLuminance() > 0.45) {
      // Clamp bright white edges down to soft obsidian charcoal
      return Color.lerp(KomaraColors.surfaceObsidian, avg, 0.14)!;
    }
    return Color.lerp(
      isDarkTheme ? KomaraColors.surfaceObsidian : KomaraColors.surfacePaper,
      avg,
      0.55,
    )!;
  }

  /// Pairs single pages into Double-Page Spreads while keeping wide 2-page spreads solo.
  static List<List<int>> buildSpreadPairs(List<PageDimensions> pages) {
    final pairs = <List<int>>[];
    int i = 0;
    while (i < pages.length) {
      if (pages[i].isWideSpread || i == 0 || i + 1 >= pages.length || pages[i + 1].isWideSpread) {
        pairs.add([i]);
        i++;
      } else {
        pairs.add([i, i + 1]);
        i += 2;
      }
    }
    return pairs;
  }
}
