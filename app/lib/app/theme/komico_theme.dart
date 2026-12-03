import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';

/// Exact Komico Visual Tokens from Section 3 of the specification.
class KomicoPalette {
  KomicoPalette._();

  static const Color canvas = Color(0xFF141414);
  static const Color ambientGlow = Color(0xFF7E49B3);
  static const Color primaryAccent = Color(0xFF3869F4);
  static const Color googleBlue = Color(0xFF4285F4);
  static const Color textPrimary = Color(0xFFF5F5F5);
  static const Color textSecondary = Color(0xFFA8A8B3);
  static const Color cream = Color(0xFFFFF2DF);
  static const Color peachBook = Color(0xFFF8B37F);

  static Color glassFill({double opacity = 0.08}) => Colors.white.withValues(alpha: opacity);
  static Color glassBorder({double opacity = 0.12}) => Colors.white.withValues(alpha: opacity);
}

class KomicoSpacing {
  const KomicoSpacing(this.scale);

  final double scale;

  double get horizontalPadding => 20.0 * scale;
  double get sectionGap => 28.0 * scale;
  double get cardRadius => 16.0;
  double get glassRadius => 20.0;
  double get minTouchTarget => math.max(48.0, 48.0 * scale);
}

ThemeData buildKomicoTheme({
  Color accentColor = KomicoPalette.primaryAccent,
  double uiScale = 1.05,
}) {
  final colorScheme = ColorScheme.dark(
    primary: accentColor,
    onPrimary: KomicoPalette.textPrimary,
    secondary: KomicoPalette.ambientGlow,
    onSecondary: KomicoPalette.textPrimary,
    surface: KomicoPalette.canvas,
    onSurface: KomicoPalette.textPrimary,
    surfaceContainerHighest: const Color(0xFF202026),
    outline: KomicoPalette.glassBorder(),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: KomicoPalette.canvas,
    canvasColor: KomicoPalette.canvas,
    splashFactory: InkSparkle.splashFactory,
    textTheme: const TextTheme(
      displaySmall: TextStyle(
        fontSize: 32,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.6,
        color: KomicoPalette.textPrimary,
        height: 1.15,
      ),
      headlineMedium: TextStyle(
        fontSize: 24,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        color: KomicoPalette.textPrimary,
      ),
      titleLarge: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        color: KomicoPalette.textPrimary,
      ),
      titleMedium: TextStyle(
        fontSize: 16.5,
        fontWeight: FontWeight.w600,
        color: KomicoPalette.textPrimary,
      ),
      bodyLarge: TextStyle(
        fontSize: 16,
        color: KomicoPalette.textPrimary,
        height: 1.45,
      ),
      bodyMedium: TextStyle(
        fontSize: 14.5,
        color: KomicoPalette.textSecondary,
        height: 1.4,
      ),
      labelLarge: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: KomicoPalette.textPrimary,
      ),
    ),
    iconTheme: IconThemeData(
      color: KomicoPalette.textPrimary,
      size: 24 * uiScale,
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        minimumSize: Size(48, math.max(52, 52 * uiScale)),
        backgroundColor: accentColor,
        foregroundColor: KomicoPalette.textPrimary,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: Size(48, math.max(50, 50 * uiScale)),
        foregroundColor: KomicoPalette.textPrimary,
        side: BorderSide(color: KomicoPalette.glassBorder(opacity: 0.18)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: KomicoPalette.glassFill(opacity: 0.07),
      contentPadding: EdgeInsets.symmetric(horizontal: 18 * uiScale, vertical: 16 * uiScale),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: KomicoPalette.glassBorder()),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: KomicoPalette.glassBorder()),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: accentColor, width: 1.5),
      ),
      hintStyle: const TextStyle(color: KomicoPalette.textSecondary),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Color(0xFF1A1A20),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
  );
}

/// Reusable blurred glassmorphic surface following Section 3.2 tokens.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.padding,
    this.borderRadius = 20.0,
    this.blurSigma = 16.0,
    this.opacity = 0.08,
    this.borderColor,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double borderRadius;
  final double blurSigma;
  final double opacity;
  final Color? borderColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(borderRadius);
    final panel = ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: Container(
          padding: padding ?? const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: KomicoPalette.glassFill(opacity: opacity),
            borderRadius: radius,
            border: Border.all(
              color: borderColor ?? KomicoPalette.glassBorder(),
              width: 1,
            ),
          ),
          child: child,
        ),
      ),
    );

    if (onTap == null) return panel;
    return Material(
      color: Colors.transparent,
      borderRadius: radius,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: panel,
      ),
    );
  }
}

/// Canvas wrapper with `#141414` background and subtly drifting `#7E49B3` (18%) top ambient glow.
class KomicoAmbientBackground extends StatefulWidget {
  const KomicoAmbientBackground({
    super.key,
    required this.child,
    this.showGlow = true,
  });

  final Widget child;
  final bool showGlow;

  @override
  State<KomicoAmbientBackground> createState() => _KomicoAmbientBackgroundState();
}

class _KomicoAmbientBackgroundState extends State<KomicoAmbientBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 14),
  );

  @override
  void initState() {
    super.initState();
    if (widget.showGlow) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant KomicoAmbientBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.showGlow && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    } else if (!widget.showGlow && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: KomicoPalette.canvas,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (widget.showGlow)
            AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final driftX = math.sin(_controller.value * math.pi * 2) * 0.18;
                return IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment(driftX, -0.95),
                        radius: 1.05,
                        colors: [
                          KomicoPalette.ambientGlow.withValues(alpha: 0.18),
                          KomicoPalette.ambientGlow.withValues(alpha: 0.05),
                          Colors.transparent,
                        ],
                        stops: const [0.0, 0.48, 1.0],
                      ),
                    ),
                  ),
                );
              },
            ),
          widget.child,
        ],
      ),
    );
  }
}

/// High-fidelity vector painter of the Komico icon from Section 3.1:
/// Warm cream `#FFF2DF`, open peach-orange book `#F8B37F` with layered cream pages,
/// thin blue string loop, and tilted royal blue `#3869F4` tag with bold cream 'K'.
class KomicoLogoMark extends StatelessWidget {
  const KomicoLogoMark({super.key, this.size = 92});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.24),
        child: CustomPaint(painter: _KomicoLogoPainter()),
      ),
    );
  }
}

class _KomicoLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Solid warm cream background (#FFF2DF)
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, h),
      Paint()..color = KomicoPalette.cream,
    );

    // Open peach-orange book (#F8B37F) peeking from top-left corner
    final bookCover = Path()
      ..moveTo(0, 0)
      ..lineTo(w * 0.49, 0)
      ..cubicTo(w * 0.47, h * 0.18, w * 0.39, h * 0.33, w * 0.24, h * 0.41)
      ..lineTo(0, h * 0.49)
      ..close();
    canvas.drawPath(
      bookCover,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFFBC496), Color(0xFFF29E63)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(Rect.fromLTWH(0, 0, w * 0.5, h * 0.5)),
    );

    // Layered cream pages inside the book
    final pages = Path()
      ..moveTo(0, 0)
      ..lineTo(w * 0.43, 0)
      ..cubicTo(w * 0.41, h * 0.15, w * 0.34, h * 0.28, w * 0.20, h * 0.35)
      ..lineTo(0, h * 0.42)
      ..close();
    canvas.drawPath(pages, Paint()..color = const Color(0xFFFFF9F0));

    // Thin blue string loop connecting book to tag
    final stringPath = Path()
      ..moveTo(w * 0.29, h * 0.30)
      ..quadraticBezierTo(w * 0.35, h * 0.39, w * 0.42, h * 0.45);
    canvas.drawPath(
      stringPath,
      Paint()
        ..color = KomicoPalette.primaryAccent
        ..strokeWidth = w * 0.024
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );

    // Tilted rounded royal blue tag (#3869F4) with soft shadow & bold cream 'K'
    canvas.save();
    canvas.translate(w * 0.57, h * 0.60);
    canvas.rotate(-14 * math.pi / 180);

    final tagRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: w * 0.50, height: h * 0.44),
      Radius.circular(w * 0.095),
    );
    canvas.drawRRect(
      tagRect.shift(Offset(w * 0.015, h * 0.025)),
      Paint()
        ..color = const Color(0x3619337A)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
    canvas.drawRRect(
      tagRect,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF4B7BFF), KomicoPalette.primaryAccent],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(tagRect.outerRect),
    );

    // Tag string eyelet
    canvas.drawCircle(
      Offset(-w * 0.17, -h * 0.14),
      w * 0.032,
      Paint()..color = KomicoPalette.cream,
    );

    // Bold cream capital 'K'
    final textPainter = TextPainter(
      text: TextSpan(
        text: 'K',
        style: TextStyle(
          color: KomicoPalette.cream,
          fontSize: w * 0.29,
          fontWeight: FontWeight.w800,
          letterSpacing: -1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    textPainter.paint(
      canvas,
      Offset(-textPainter.width / 2 + w * 0.02, -textPainter.height / 2),
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
