import 'package:flutter/material.dart';

/// Komara "Editorial Ink & Vermilion" design tokens (Section 2.2 & 2.3).
abstract final class KomaraColors {
  /// Default Dark Mode canvas; prevents halation during multi-hour reading binges.
  static const Color surfaceObsidian = Color(0xFF111216);
  static const Color surfaceObsidianElevated = Color(0xFF191B22);
  static const Color surfaceObsidianContainer = Color(0xFF21242E);

  /// Primary dark-mode text (WCAG AA >= 4.5:1 without pure-white glare).
  static const Color onSurfaceSoft = Color(0xFFECEAF0);
  static const Color onSurfaceMuted = Color(0xFFA7A5B2);

  /// Optional Pure Black OLED canvas.
  static const Color surfaceAmoled = Color(0xFF000000);
  static const Color surfaceAmoledElevated = Color(0xFF0D0E12);

  /// Warm archival paper light-mode canvas.
  static const Color surfacePaper = Color(0xFFFAF8F5);
  static const Color surfacePaperElevated = Color(0xFFF2EEE7);
  static const Color onPaperInk = Color(0xFF19181A);
  static const Color onPaperMuted = Color(0xFF5D5B64);

  /// Editorial hanko-stamp crimson — reserved for 1 primary CTA per screen, active pill, progress bars.
  static const Color primaryVermilion = Color(0xFFD9483B);
  static const Color primaryVermilionDark = Color(0xFFB5362B);

  /// Muted slate ink for secondary badges, dividers, and inactive controls.
  static const Color secondarySlate = Color(0xFF4E5D78);

  /// Reserved exclusively for bookmarks, star ratings, and highlight badges.
  static const Color tertiaryAmber = Color(0xFFE09F3E);

  /// Subtle muted plum top-bar tint whenever Incognito Mode is active.
  static const Color incognitoTint = Color(0xFF2B2338);

  /// Semantic status tones.
  static const Color successJade = Color(0xFF3FA36C);
  static const Color errorCrimson = Color(0xFFE05252);
}

/// Strict 8dp structural baseline spacing tokens.
abstract final class KomaraSpacing {
  static const double xs = 4.0;
  static const double sm = 8.0;
  static const double md = 16.0;
  static const double lg = 24.0;
  static const double xl = 32.0;

  static const double minTouchTarget = 48.0;
}

/// Shape radii tokens.
abstract final class KomaraRadii {
  static const double card = 16.0;
  static const double chip = 12.0;
  static const double sheet = 24.0;
  static const double pill = 999.0;

  static final BorderRadius cardBorder = BorderRadius.circular(card);
  static final BorderRadius chipBorder = BorderRadius.circular(chip);
  static final BorderRadius sheetBorder = const BorderRadius.vertical(
    top: Radius.circular(sheet),
  );
  static final BorderRadius pillBorder = BorderRadius.circular(pill);
}

enum KomaraThemeMode {
  obsidianDark,
  amoledBlack,
  warmPaperLight,
  system,
}

enum MotionSpeed {
  normal,
  fast,
  reduced;

  Duration scale(Duration base, {bool systemDisableAnimations = false}) {
    if (systemDisableAnimations || this == MotionSpeed.reduced) {
      return Duration.zero;
    }
    if (this == MotionSpeed.fast) {
      return Duration(milliseconds: (base.inMilliseconds * 0.6).round());
    }
    return base;
  }
}
