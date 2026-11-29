import 'package:flutter/material.dart';
import '../../core/database/models.dart';

/// GPU Color Filter composer (Section 6.1):
/// Warm Amber tint, software dimming below system minimum, Contrast boost,
/// E-Ink High-Contrast Grayscale, and Invert.
abstract final class ReaderColorFilterBuilder {
  static List<double> identity() => <double>[
        1, 0, 0, 0, 0,
        0, 1, 0, 0, 0,
        0, 0, 1, 0, 0,
        0, 0, 0, 1, 0,
      ];

  static List<double> multiply(List<double> a, List<double> b) {
    final out = List<double>.filled(20, 0);
    for (int row = 0; row < 4; row++) {
      for (int col = 0; col < 5; col++) {
        double sum = 0;
        for (int k = 0; k < 4; k++) {
          sum += a[row * 5 + k] * b[k * 5 + col];
        }
        if (col == 4) sum += a[row * 5 + 4];
        out[row * 5 + col] = sum;
      }
    }
    return out;
  }

  static List<double> buildMatrix(ReaderColorFilterState state) {
    var m = identity();
    if (!state.enabled) return m;

    // 1. E-Ink High-Contrast Grayscale
    if (state.eInkGrayscale) {
      const gray = <double>[
        0.299, 0.587, 0.114, 0, 0,
        0.299, 0.587, 0.114, 0, 0,
        0.299, 0.587, 0.114, 0, 0,
        0, 0, 0, 1, 0,
      ];
      m = multiply(gray, m);
    }

    // 2. Contrast boost
    final c = state.eInkGrayscale ? (state.contrastBoost * 1.25).clamp(0.8, 2.0) : state.contrastBoost;
    if ((c - 1.0).abs() > 0.01) {
      final t = 128.0 * (1.0 - c);
      m = multiply(<double>[
        c, 0, 0, 0, t,
        0, c, 0, 0, t,
        0, 0, c, 0, t,
        0, 0, 0, 1, 0,
      ], m);
    }

    // 3. Warm Amber night reading tint
    if (state.warmAmber > 0.01) {
      final w = state.warmAmber.clamp(0.0, 1.0);
      m = multiply(<double>[
        1.0, 0, 0, 0, 18.0 * w,
        0, 1.0 - 0.14 * w, 0, 0, 6.0 * w,
        0, 0, 1.0 - 0.36 * w, 0, 0,
        0, 0, 0, 1, 0,
      ], m);
    }

    // 4. Invert
    if (state.invert) {
      const inv = <double>[
        -1, 0, 0, 0, 255,
        0, -1, 0, 0, 255,
        0, 0, -1, 0, 255,
        0, 0, 0, 1, 0,
      ];
      m = multiply(inv, m);
    }

    // 5. Software dimming below hardware minimum brightness
    if (state.softwareDim > 0.01) {
      final scale = (1.0 - state.softwareDim.clamp(0.0, 0.78));
      m = multiply(<double>[
        scale, 0, 0, 0, 0,
        0, scale, 0, 0, 0,
        0, 0, scale, 0, 0,
        0, 0, 0, 1, 0,
      ], m);
    }

    return m;
  }

  static Widget wrap({
    required ReaderColorFilterState state,
    required Widget child,
  }) {
    if (!state.enabled) return child;
    return ColorFiltered(
      colorFilter: ColorFilter.matrix(buildMatrix(state)),
      child: child,
    );
  }
}
