import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'color_tokens.dart';
import 'typography.dart';

/// Builds Material 3 Expressive themes for Komara with Dynamic Color support,
/// Obsidian/AMOLED/Paper fallback palettes, optical geometry, and WCAG AA contrast clamping.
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
              secondaryContainer: KomaraColors.secondarySlate.withValues(alpha: isDark ? 0.26 : 0.14),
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
              surfaceContainerHigh: isDark ? const Color(0xFF252936) : const Color(0xFFE6DFD3),
              surfaceContainerHighest: isDark ? const Color(0xFF2F3444) : const Color(0xFFDFD7C9),
              onSurfaceVariant: onSurfaceMuted,
              outline: KomaraColors.secondarySlate.withValues(alpha: 0.36),
              outlineVariant: KomaraColors.secondarySlate.withValues(alpha: isDark ? 0.20 : 0.16),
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
      splashFactory: InkSparkle.splashFactory,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: canvas,
        foregroundColor: onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 16,
        titleTextStyle: textTheme.headlineMedium,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: elevated,
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.primary.withValues(alpha: isDark ? 0.20 : 0.14),
        indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? scheme.primary : onSurfaceMuted,
            size: 23,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return textTheme.labelMedium!.copyWith(
            color: selected ? scheme.onSurface : onSurfaceMuted,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          );
        }),
        height: 68,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      cardTheme: CardThemeData(
        color: elevated,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: KomaraRadii.cardBorder,
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7)),
        ),
        margin: EdgeInsets.zero,
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        minVerticalPadding: 10,
        iconColor: onSurfaceMuted,
        titleTextStyle: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        subtitleTextStyle: textTheme.bodySmall,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: elevated,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.8)),
        backgroundColor: elevated,
        selectedColor: scheme.primary.withValues(alpha: isDark ? 0.22 : 0.14),
        checkmarkColor: scheme.primary,
        showCheckmark: false,
        labelStyle: textTheme.labelMedium,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: elevated,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(KomaraRadii.sheet)),
        ),
        showDragHandle: true,
        dragHandleColor: scheme.outline,
        dragHandleSize: const Size(36, 4),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: elevated,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(KomaraRadii.sheet)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: Colors.white,
          minimumSize: const Size(KomaraSpacing.minTouchTarget, KomaraSpacing.minTouchTarget),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: const StadiumBorder(),
          textStyle: textTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(KomaraSpacing.minTouchTarget, KomaraSpacing.minTouchTarget),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: const StadiumBorder(),
          side: BorderSide(color: scheme.outlineVariant),
          textStyle: textTheme.labelLarge,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: Colors.white,
        shape: const StadiumBorder(),
        elevation: 2,
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withValues(alpha: 0.65),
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
