import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import 'color_tokens.dart';

/// Unified Editorial Ink Motion & Spring Physics System.
/// Respects both system `MediaQuery.disableAnimations` and Komara's in-app [MotionSpeed].
class KomaraMotionSpec {
  final Duration micro;
  final Duration short;
  final Duration medium;
  final Duration long;
  final Curve standard;
  final Curve decelerate;
  final Curve accelerate;
  final Curve spring;
  final bool reduced;

  const KomaraMotionSpec({
    required this.micro,
    required this.short,
    required this.medium,
    required this.long,
    required this.standard,
    required this.decelerate,
    required this.accelerate,
    required this.spring,
    required this.reduced,
  });

  static const KomaraMotionSpec normal = KomaraMotionSpec(
    micro: Duration(milliseconds: 110),
    short: Duration(milliseconds: 210),
    medium: Duration(milliseconds: 320),
    long: Duration(milliseconds: 440),
    standard: Curves.easeOutCubic,
    decelerate: Curves.easeOutQuart,
    accelerate: Curves.easeInCubic,
    spring: Curves.easeOutBack,
    reduced: false,
  );

  static const KomaraMotionSpec fast = KomaraMotionSpec(
    micro: Duration(milliseconds: 70),
    short: Duration(milliseconds: 130),
    medium: Duration(milliseconds: 200),
    long: Duration(milliseconds: 280),
    standard: Curves.easeOutCubic,
    decelerate: Curves.easeOutQuart,
    accelerate: Curves.easeInCubic,
    spring: Curves.easeOutCubic,
    reduced: false,
  );

  static const KomaraMotionSpec minimal = KomaraMotionSpec(
    micro: Duration.zero,
    short: Duration(milliseconds: 60),
    medium: Duration(milliseconds: 90),
    long: Duration(milliseconds: 120),
    standard: Curves.linear,
    decelerate: Curves.linear,
    accelerate: Curves.linear,
    spring: Curves.linear,
    reduced: true,
  );

  static KomaraMotionSpec resolve(BuildContext context, MotionSpeed speed) {
    final platformDisabled = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (platformDisabled || speed == MotionSpeed.reduced) return minimal;
    return speed == MotionSpeed.fast ? fast : normal;
  }
}

/// Subtle physical press-scale micro-interaction (1.0 -> 0.968) with optional light haptic.
/// Wraps cover cards, showcase cards, and primary surfaces for responsive 120fps feel.
class KomaraPressScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;
  final bool haptic;
  final BorderRadius? borderRadius;

  const KomaraPressScale({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.968,
    this.haptic = false,
    this.borderRadius,
  });

  @override
  State<KomaraPressScale> createState() => _KomaraPressScaleState();
}

class _KomaraPressScaleState extends State<KomaraPressScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final disabled = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap != null || widget.onLongPress != null ? (_) => _setPressed(true) : null,
      onTapUp: (_) => _setPressed(false),
      onTapCancel: () => _setPressed(false),
      onTap: widget.onTap == null
          ? null
          : () {
              if (widget.haptic) HapticFeedback.selectionClick();
              widget.onTap!();
            },
      onLongPress: widget.onLongPress,
      child: AnimatedScale(
        scale: (!disabled && _pressed) ? widget.pressedScale : 1.0,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// Gentle staggered entrance (fade + subtle 10dp vertical lift) for section groups and onboarding cards.
/// Automatically skips motion when animations are disabled.
class KomaraEntrance extends StatefulWidget {
  final Widget child;
  final int index;
  final Duration stepDelay;
  final Offset beginOffset;

  const KomaraEntrance({
    super.key,
    required this.child,
    this.index = 0,
    this.stepDelay = const Duration(milliseconds: 40),
    this.beginOffset = const Offset(0, 0.04),
  });

  @override
  State<KomaraEntrance> createState() => _KomaraEntranceState();
}

class _KomaraEntranceState extends State<KomaraEntrance> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _opacity;
  late final Animation<Offset> _slide;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    final curved = CurvedAnimation(parent: _ctrl, curve: Curves.easeOutQuart);
    _opacity = curved;
    _slide = Tween<Offset>(begin: widget.beginOffset, end: Offset.zero).animate(curved);

    final delay = widget.stepDelay * widget.index.clamp(0, 6);
    if (delay == Duration.zero) {
      _ctrl.forward();
    } else {
      Future<void>.delayed(delay, () {
        if (mounted) _ctrl.forward();
      });
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) {
      return widget.child;
    }
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(position: _slide, child: widget.child),
    );
  }
}

/// Quiet tonal pulse placeholder for loading cover images (isolated in RepaintBoundary).
class KomaraShimmer extends StatefulWidget {
  final BorderRadius? borderRadius;

  const KomaraShimmer({super.key, this.borderRadius});

  @override
  State<KomaraShimmer> createState() => _KomaraShimmerState();
}

class _KomaraShimmerState extends State<KomaraShimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          final color = Color.lerp(
            scheme.surfaceContainerLow,
            scheme.surfaceContainerHigh,
            Curves.easeInOut.transform(_ctrl.value),
          );
          return Container(
            decoration: BoxDecoration(
              color: color,
              borderRadius: widget.borderRadius,
            ),
          );
        },
      ),
    );
  }
}

/// Shared-axis editorial route transition for GoRouter sub-pages.
CustomTransitionPage<T> buildKomaraPage<T>({
  required GoRouterState state,
  required Widget child,
  bool fadeOnly = false,
}) {
  return CustomTransitionPage<T>(
    key: state.pageKey,
    child: child,
    transitionDuration: const Duration(milliseconds: 280),
    reverseTransitionDuration: const Duration(milliseconds: 220),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) {
        return child;
      }
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutQuart,
        reverseCurve: Curves.easeInCubic,
      );
      if (fadeOnly) {
        return FadeTransition(opacity: curved, child: child);
      }
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0.035, 0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}
