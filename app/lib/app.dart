import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/router/app_router.dart';
import 'core/state/komara_providers.dart';
import 'core/theme/color_tokens.dart';
import 'core/theme/komara_theme.dart';

/// Root Komara Application Widget with Material You DynamicColorBuilder,
/// optimized Riverpod selectors, and smooth animated theme morphing.
class KomaraApp extends ConsumerWidget {
  const KomaraApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(settingsProvider.select((s) => s.themeMode));
    final dynamicColor = ref.watch(settingsProvider.select((s) => s.dynamicColor));
    final motionSpeed = ref.watch(settingsProvider.select((s) => s.motionSpeed));
    final router = ref.watch(appRouterProvider);

    final materialThemeMode = switch (themeMode) {
      KomaraThemeMode.warmPaperLight => ThemeMode.light,
      KomaraThemeMode.system => ThemeMode.system,
      KomaraThemeMode.obsidianDark || KomaraThemeMode.amoledBlack => ThemeMode.dark,
    };

    final themeDuration = switch (motionSpeed) {
      MotionSpeed.reduced => Duration.zero,
      MotionSpeed.fast => const Duration(milliseconds: 160),
      MotionSpeed.normal => const Duration(milliseconds: 280),
    };

    return DynamicColorBuilder(
      builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
        final lightTheme = KomaraTheme.build(
          brightness: Brightness.light,
          amoledBlack: false,
          dynamicScheme: dynamicColor ? lightDynamic : null,
        );
        final darkTheme = KomaraTheme.build(
          brightness: Brightness.dark,
          amoledBlack: themeMode == KomaraThemeMode.amoledBlack,
          dynamicScheme: dynamicColor ? darkDynamic : null,
        );

        return MaterialApp.router(
          title: 'Komara',
          debugShowCheckedModeBanner: false,
          themeMode: materialThemeMode,
          theme: lightTheme,
          darkTheme: darkTheme,
          themeAnimationDuration: themeDuration,
          themeAnimationCurve: Curves.easeOutCubic,
          routerConfig: router,
        );
      },
    );
  }
}
