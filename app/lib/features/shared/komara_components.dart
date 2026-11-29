import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/color_tokens.dart';

/// Geometric "K" constellation mark (three interlocking panel frames + diagonal page-turn cut).
/// Matches the native Android adaptive icon layer for cohesive brand identity.
class KomaraBrandMark extends StatelessWidget {
  final double size;
  final Color? inkColor;
  final Color? accentColor;

  const KomaraBrandMark({
    super.key,
    this.size = 44,
    this.inkColor,
    this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.square(size),
        painter: _KomaraMarkPainter(
          ink: inkColor ?? scheme.onSurface,
          accent: accentColor ?? scheme.primary,
          frameBorder: scheme.outlineVariant,
        ),
      ),
    );
  }
}

class _KomaraMarkPainter extends CustomPainter {
  final Color ink;
  final Color accent;
  final Color frameBorder;

  const _KomaraMarkPainter({
    required this.ink,
    required this.accent,
    required this.frameBorder,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final r = Radius.circular(w * 0.12);

    // Subtle outer constellation panel frame
    final framePaint = Paint()
      ..color = frameBorder
      ..style = PaintingStyle.stroke
      ..strokeWidth = (w * 0.035).clamp(1.0, 2.2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.04, h * 0.04, w * 0.92, h * 0.92), Radius.circular(w * 0.24)),
      framePaint,
    );

    final inkPaint = Paint()..color = ink..style = PaintingStyle.fill;
    final accentPaint = Paint()..color = accent..style = PaintingStyle.fill;

    // Panel 1: Left vertical spine pillar
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.22, h * 0.20, w * 0.16, h * 0.60), r),
      inkPaint,
    );

    // Panel 2: Upper-right diagonal comic panel cut
    final upper = Path()
      ..moveTo(w * 0.44, h * 0.46)
      ..lineTo(w * 0.64, h * 0.20)
      ..lineTo(w * 0.80, h * 0.20)
      ..lineTo(w * 0.58, h * 0.48)
      ..close();
    canvas.drawPath(upper, inkPaint);

    // Panel 3: Lower-right vermilion hanko-accent page-turn stroke
    final lower = Path()
      ..moveTo(w * 0.46, h * 0.51)
      ..lineTo(w * 0.60, h * 0.47)
      ..lineTo(w * 0.80, h * 0.80)
      ..lineTo(w * 0.62, h * 0.80)
      ..close();
    canvas.drawPath(lower, accentPaint);
  }

  @override
  bool shouldRepaint(covariant _KomaraMarkPainter oldDelegate) =>
      oldDelegate.ink != ink ||
      oldDelegate.accent != accent ||
      oldDelegate.frameBorder != frameBorder;
}

/// Consistent geometric section header across Home, Shelf, Browse, and Settings.
class KomaraSectionHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  const KomaraSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(16, 22, 16, 10),
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleLarge),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: theme.textTheme.bodySmall),
                ],
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Quiet uppercase editorial group label for grouped settings & source lists.
class KomaraGroupLabel extends StatelessWidget {
  final String label;
  final EdgeInsetsGeometry padding;

  const KomaraGroupLabel(
    this.label, {
    super.key,
    this.padding = const EdgeInsets.fromLTRB(20, 20, 20, 8),
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Text(
        label.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              letterSpacing: 1.1,
              fontWeight: FontWeight.w700,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
      ),
    );
  }
}

/// Optically balanced Material 3 grouped container (replaces repetitive stacked individual cards).
/// Automatically inserts hairline dividers aligned cleanly between child rows.
class KomaraGroupedSection extends StatelessWidget {
  final List<Widget> children;
  final EdgeInsetsGeometry margin;
  final double dividerIndent;

  const KomaraGroupedSection({
    super.key,
    required this.children,
    this.margin = const EdgeInsets.symmetric(horizontal: 16),
    this.dividerIndent = 64,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = <Widget>[];
    for (int i = 0; i < children.length; i++) {
      items.add(children[i]);
      if (i < children.length - 1) {
        items.add(Divider(
          height: 1,
          thickness: 1,
          indent: dividerIndent,
          endIndent: 16,
          color: scheme.outlineVariant.withValues(alpha: 0.6),
        ));
      }
    }
    return Padding(
      padding: margin,
      child: Material(
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: KomaraRadii.cardBorder,
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: items,
        ),
      ),
    );
  }
}

/// Calm tonal rounded-square icon badge (36x36dp, 10dp radius) — preserves Von Restorff restraint
/// so Vermilion stays reserved strictly for the primary CTA & progress indicators.
class KomaraIconBadge extends StatelessWidget {
  final IconData icon;
  final Color? color;
  final bool highlight;

  const KomaraIconBadge({
    super.key,
    required this.icon,
    this.color,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = color ?? (highlight ? scheme.primary : scheme.onSurface);
    final bg = highlight
        ? scheme.primary.withValues(alpha: 0.14)
        : scheme.surfaceContainerHigh.withValues(alpha: 0.72);
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      alignment: Alignment.center,
      child: Icon(icon, size: 19, color: fg),
    );
  }
}

/// Unified optically geometric sliding-thumb segmented bar used identically across
/// Shelf (`Local | Synced`), Browse (`Sources | Extensions | Repos | Clips`), and Work Detail.
class KomaraSegmentedBar<T> extends StatelessWidget {
  final List<(T value, String label)> segments;
  final T selected;
  final ValueChanged<T> onChanged;
  final double height;

  const KomaraSegmentedBar({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.height = 42,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final count = segments.length;
    final activeIdx = segments.indexWhere((s) => s.$1 == selected).clamp(0, count - 1);
    final alignmentX = count <= 1 ? 0.0 : -1.0 + (2.0 * activeIdx / (count - 1));

    return Container(
      height: height,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.75)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final thumbWidth = constraints.maxWidth / count;
          return Stack(
            children: [
              AnimatedAlign(
                alignment: Alignment(alignmentX, 0),
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                child: Container(
                  width: thumbWidth,
                  height: double.infinity,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: scheme.outline.withValues(alpha: 0.25),
                    ),
                  ),
                ),
              ),
              Row(
                children: segments.map((seg) {
                  final isSelected = seg.$1 == selected;
                  return Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () {
                        if (!isSelected) {
                          HapticFeedback.selectionClick();
                          onChanged(seg.$1);
                        }
                      },
                      child: Center(
                        child: AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 180),
                          style: Theme.of(context).textTheme.labelMedium!.copyWith(
                                color: isSelected ? scheme.onSurface : scheme.onSurfaceVariant,
                                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                              ),
                          child: Text(
                            seg.$2,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Unified sleek search input pill used identically in Browse, Global Search, and History.
class KomaraSearchField extends StatelessWidget {
  final TextEditingController? controller;
  final String hintText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final Widget? trailing;
  final bool autofocus;

  const KomaraSearchField({
    super.key,
    this.controller,
    required this.hintText,
    this.onChanged,
    this.onSubmitted,
    this.trailing,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 48,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.8)),
      ),
      padding: const EdgeInsets.only(left: 14, right: 6),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 20, color: scheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              autofocus: autofocus,
              onChanged: onChanged,
              onSubmitted: onSubmitted,
              style: Theme.of(context).textTheme.bodyMedium,
              decoration: InputDecoration(
                hintText: hintText,
                hintStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Quiet, balanced geometric empty state used consistently across every screen.
class KomaraEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const KomaraEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: scheme.outlineVariant),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 28, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 18),
            Text(title, style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: 6),
            Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 20),
              FilledButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}
