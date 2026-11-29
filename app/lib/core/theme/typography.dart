import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Komara typography system (Section 2.3):
/// - Display & headers: Plus Jakarta Sans (w700/w800, tight tracking -0.5 to -0.2)
/// - Body & lists: Inter (w400/w500/w600, 1.45 line-height)
/// - Mandatory tabular numerals for chapter numbers, unread badges, scores, timestamps.
abstract final class KomaraTypography {
  static const List<FontFeature> tabularFeatures = [FontFeature.tabularFigures()];

  static TextStyle numericStyle(TextStyle? base) {
    return (base ?? const TextStyle()).copyWith(
      fontFeatures: tabularFeatures,
    );
  }

  static TextTheme buildTextTheme(Color primaryColor, Color mutedColor) {
    TextStyle displayFont({
      required double size,
      required FontWeight weight,
      required double letterSpacing,
      double height = 1.18,
      Color? color,
    }) {
      return GoogleFonts.plusJakartaSans(
        fontSize: size,
        fontWeight: weight,
        letterSpacing: letterSpacing,
        height: height,
        color: color ?? primaryColor,
      );
    }

    TextStyle bodyFont({
      required double size,
      required FontWeight weight,
      double height = 1.45,
      double letterSpacing = 0.0,
      Color? color,
    }) {
      return GoogleFonts.inter(
        fontSize: size,
        fontWeight: weight,
        height: height,
        letterSpacing: letterSpacing,
        color: color ?? primaryColor,
      );
    }

    return TextTheme(
      displayLarge: displayFont(
        size: 32,
        weight: FontWeight.w800,
        letterSpacing: -0.5,
      ),
      displayMedium: displayFont(
        size: 26,
        weight: FontWeight.w800,
        letterSpacing: -0.4,
      ),
      headlineMedium: displayFont(
        size: 22,
        weight: FontWeight.w700,
        letterSpacing: -0.35,
      ),
      headlineSmall: displayFont(
        size: 19,
        weight: FontWeight.w700,
        letterSpacing: -0.25,
      ),
      titleLarge: displayFont(
        size: 18,
        weight: FontWeight.w700,
        letterSpacing: -0.2,
      ),
      titleMedium: displayFont(
        size: 15,
        weight: FontWeight.w700,
        letterSpacing: -0.15,
      ),
      titleSmall: bodyFont(
        size: 13,
        weight: FontWeight.w600,
        height: 1.35,
      ),
      bodyLarge: bodyFont(
        size: 15,
        weight: FontWeight.w400,
        height: 1.45,
      ),
      bodyMedium: bodyFont(
        size: 13.5,
        weight: FontWeight.w400,
        height: 1.45,
      ),
      bodySmall: bodyFont(
        size: 12,
        weight: FontWeight.w400,
        height: 1.4,
        color: mutedColor,
      ),
      labelLarge: bodyFont(
        size: 13.5,
        weight: FontWeight.w600,
        height: 1.2,
      ),
      labelMedium: bodyFont(
        size: 12,
        weight: FontWeight.w600,
        height: 1.2,
      ),
      labelSmall: bodyFont(
        size: 10.5,
        weight: FontWeight.w600,
        height: 1.2,
        color: mutedColor,
      ),
    );
  }
}
