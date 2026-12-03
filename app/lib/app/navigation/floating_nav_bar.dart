import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/komico_theme.dart';

/// Floating blurred glass capsule bottom navigation bar (Section 5).
/// Strictly 4 tabs in exact order: Home, Clips [ALPHA], Browse, Settings.
class KomicoFloatingNavBar extends StatelessWidget {
  const KomicoFloatingNavBar({
    super.key,
    required this.currentIndex,
    required this.onSelected,
    required this.accentColor,
    this.blurSigma = 16.0,
  });

  final int currentIndex;
  final ValueChanged<int> onSelected;
  final Color accentColor;
  final double blurSigma;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(34),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
            child: Material(
              type: MaterialType.transparency,
              child: Container(
                height: 68,
                decoration: BoxDecoration(
                  color: const Color(0xFF1A1A22).withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(34),
                  border: Border.all(
                    color: KomicoPalette.glassBorder(opacity: 0.14),
                    width: 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.38),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    _NavTabItem(
                      label: 'Home',
                      icon: Icons.home_rounded,
                      selected: currentIndex == 0,
                      accentColor: accentColor,
                      onTap: () => onSelected(0),
                    ),
                    _NavTabItem(
                      label: 'Clips',
                      icon: Icons.play_circle_rounded,
                      badge: 'ALPHA',
                      selected: currentIndex == 1,
                      accentColor: accentColor,
                      onTap: () => onSelected(1),
                    ),
                    _NavTabItem(
                      label: 'Browse',
                      icon: Icons.explore_rounded,
                      selected: currentIndex == 2,
                      accentColor: accentColor,
                      onTap: () => onSelected(2),
                    ),
                    _NavTabItem(
                      label: 'Settings',
                      icon: Icons.settings_rounded,
                      selected: currentIndex == 3,
                      accentColor: accentColor,
                      onTap: () => onSelected(3),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavTabItem extends StatelessWidget {
  const _NavTabItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.accentColor,
    required this.onTap,
    this.badge,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? accentColor : KomicoPalette.textSecondary;

    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: badge != null ? '$label ($badge)' : label,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(28),
          child: SizedBox(
            height: 68,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    AnimatedScale(
                      scale: selected ? 1.08 : 1.0,
                      duration: const Duration(milliseconds: 180),
                      child: Icon(icon, color: fg, size: 25),
                    ),
                    if (badge != null)
                      Positioned(
                        right: -24,
                        top: -6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: accentColor.withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            badge!,
                            style: const TextStyle(
                              fontSize: 8,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                              color: KomicoPalette.textPrimary,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: fg,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
