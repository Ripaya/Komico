import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'color_tokens.dart';
import 'typography.dart';

/// Builds Material 3 Expressive themes for Komara with Dynamic Color support,
/// Obsidian/AMOLED/Paper fallback palettes, and WCAG AA contrast clamping.
abstract final class KomaraTheme {
  /// Computes WCAG 2.1 contrast ratio between two colors (must be >= 4.5 for AA).
  static double contrastRatio(Color a, Color b) {
    final l1 = a.computeLuminance();
    final l2 = b.computeLuminance();
    final lighter = math.max(l1, l2);
    final darker = math.min(l1, l2);
    return (lighter + 0.05) / (darker + 0.05);
  }

  /// Clamps a cover-derived accent seed so foreground text always meets WCAG AA >= 4.5:1.
  static Color clampAccentForSurface(Color seed, Color surface) {
    final hsl = HSLColor.fromColor(seed);
    final isDarkSurface = surface.computeLuminance() < 0.25;
    double lightness = hsl.lightness.clamp(isDarkSurface ? 0.56 : 0.28, isDarkSurface ? 0.72 : 0.44);
    final saturation = hsl.saturation.clamp(0.28, 0.65);

    for (int i = 0; i < 8; i++) {
      final candidate = hsl.withSaturation(saturation).withLightness(lightness).toColor();
      if (contrastRatio(candidate, surface) >= 4.5) {
        return candidate;
      }
      lightness = isDarkSurface
          ? (lightness + 0.05).clamp(0.0, 0.92)
          : (lightness - 0.05).clamp(0.12, 1.0);
    }
    return isDarkSurface ? KomaraColors.primaryVermilion : KomaraColors.primaryVermilionDark;
  }

  static ThemeData build({
    required Brightness brightness,
    required bool amoledBlack,
    ColorScheme? dynamicScheme,
    Color? coverAccentSeed,
  }) {
    final isDark = brightness == Brightness.dark;
    final canvas = isDark
        ? (amoledBlack ? KomaraColors.surfaceAmoled : KomaraColors.surfaceObsidian)
        : KomaraColors.surfacePaper;
    final elevated = isDark
        ? (amoledBlack ? KomaraColors.surfaceAmoledElevated : KomaraColors.surfaceObsidianElevated)
        : KomaraColors.surfacePaperElevated;
    final onSurface = isDark ? KomaraColors.onSurfaceSoft : KomaraColors.onPaperInk;
    final onSurfaceMuted = isDark ? KomaraColors.onSurfaceMuted : KomaraColors.onPaperMuted;

    final Color primary = coverAccentSeed != null
        ? clampAccentForSurface(coverAccentSeed, canvas)
        : (dynamicScheme?.primary ?? KomaraColors.primaryVermilion);

    final ColorScheme scheme = (dynamicScheme ??
            ColorScheme(
              brightness: brightness,
              primary: primary,
              onPrimary: Colors.white,
              primaryContainer: primary.withValues(alpha: isDark ? 0.22 : 0.14),
              onPrimaryContainer: isDark ? KomaraColors.onSurfaceSoft : KomaraColors.onPaperInk,
              secondary: KomaraColors.secondarySlate,
              onSecondary: Colors.white,
              secondaryContainer: KomaraColors.secondarySlate.withValues(alpha: isDark ? 0.28 : 0.16),
              onSecondaryContainer: onSurface,
              tertiary: KomaraColors.tertiaryAmber,
              onTertiary: const Color(0xFF1D1405),
              tertiaryContainer: KomaraColors.tertiaryAmber.withValues(alpha: 0.2),
              onTertiaryContainer: onSurface,
              error: KomaraColors.errorCrimson,
              onError: Colors.white,
              surface: canvas,
              onSurface: onSurface,
              surfaceContainerLowest: canvas,
              surfaceContainerLow: elevated,
              surfaceContainer: isDark ? KomaraColors.surfaceObsidianContainer : const Color(0xFFECE6DC),
              surfaceContainerHigh: isDark ? const Color(0xFF282C38) : const Color(0xFFE4DDD1),
              surfaceContainerHighest: isDark ? const Color(0xFF323746) : const Color(0xFFDDD5C7),
              onSurfaceVariant: onSurfaceMuted,
              outline: KomaraColors.secondarySlate.withValues(alpha: 0.38),
              outlineVariant: KomaraColors.secondarySlate.withValues(alpha: 0.18),
            ))
        .copyWith(
      primary: primary,
      surface: canvas,
      onSurface: onSurface,
      onSurfaceVariant: onSurfaceMuted,
      tertiary: KomaraColors.tertiaryAmber,
      surfaceContainerLowest: canvas,
      surfaceContainerLow: elevated,
    );

    final textTheme = KomaraTypography.buildTextTheme(onSurface, onSurfaceMuted);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: canvas,
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: canvas,
        foregroundColor: onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.headlineMedium,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: elevated,
        indicatorColor: scheme.primary.withValues(alpha: isDark ? 0.24 : 0.16),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? scheme.primary : onSurfaceMuted,
            size: 24,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return textTheme.labelMedium!.copyWith(
            color: selected ? scheme.primary : onSurfaceMuted,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          );
        }),
        height: 70,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      cardTheme: CardThemeData(
        color: elevated,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: KomaraRadii.cardBorder,
          side: BorderSide(color: scheme.outlineVariant),
        ),
        margin: EdgeInsets.zero,
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: KomaraRadii.chipBorder),
        side: BorderSide(color: scheme.outlineVariant),
        backgroundColor: elevated,
        selectedColor: scheme.primary.withValues(alpha: 0.22),
        labelStyle: textTheme.labelMedium,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: elevated,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(KomaraRadii.sheet)),
        ),
        showDragHandle: true,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: elevated,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(KomaraRadii.sheet)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: Colors.white,
          minimumSize: const Size(KomaraSpacing.minTouchTarget, KomaraSpacing.minTouchTarget),
          shape: const StadiumBorder(),
          textStyle: textTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(KomaraSpacing.minTouchTarget, KomaraSpacing.minTouchTarget),
          shape: const StadiumBorder(),
          side: BorderSide(color: scheme.outline),
          textStyle: textTheme.labelLarge,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: Colors.white,
        shape: const StadiumBorder(),
        elevation: 3,
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? const Color(0xFF232631) : const Color(0xFF1F1E24),
        contentTextStyle: textTheme.bodyMedium?.copyWith(color: KomaraColors.onSurfaceSoft),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}
