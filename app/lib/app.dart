import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/router/app_router.dart';
import 'core/state/komara_providers.dart';
import 'core/theme/color_tokens.dart';
import 'core/theme/komara_theme.dart';

/// Root Komara Application Widget with Material You DynamicColorBuilder
/// and Editorial Ink fallback palettes (Obsidian Dark, AMOLED Black, Warm Paper Light).
class KomaraApp extends ConsumerWidget {
  const KomaraApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final router = ref.watch(appRouterProvider);

    final materialThemeMode = switch (settings.themeMode) {
      KomaraThemeMode.warmPaperLight => ThemeMode.light,
      KomaraThemeMode.system => ThemeMode.system,
      KomaraThemeMode.obsidianDark || KomaraThemeMode.amoledBlack => ThemeMode.dark,
    };

    return DynamicColorBuilder(
      builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
        final lightTheme = KomaraTheme.build(
          brightness: Brightness.light,
          amoledBlack: false,
          dynamicScheme: settings.dynamicColor ? lightDynamic : null,
        );
        final darkTheme = KomaraTheme.build(
          brightness: Brightness.dark,
          amoledBlack: settings.themeMode == KomaraThemeMode.amoledBlack,
          dynamicScheme: settings.dynamicColor ? darkDynamic : null,
        );

        return MaterialApp.router(
          title: 'Komara',
          debugShowCheckedModeBanner: false,
          themeMode: materialThemeMode,
          theme: lightTheme,
          darkTheme: darkTheme,
          routerConfig: router,
        );
      },
    );
  }
}
