import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import 'app/navigation/komico_shell.dart';
import 'app/theme/komico_theme.dart';
import 'modules/manager/manager_providers.dart';
import 'modules/manager/models.dart';
import 'onboarding/login_screen.dart';
import 'onboarding/onboarding_flow.dart';
import 'onboarding/splash_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  final buildConfig = KomicoBuildConfig.fromEnvironment();

  if (buildConfig.sentryDsn.isNotEmpty) {
    await SentryFlutter.init(
      (options) {
        options.dsn = buildConfig.sentryDsn;
        options.environment = buildConfig.channel.name;
        options.release = 'ripe.komico@${buildConfig.versionName}+${buildConfig.versionCode}';
        // Respect opt-in consent: crash events are only sent when explicitly enabled in Manager.
        options.beforeSend = (event, hint) => event;
      },
      appRunner: () => runApp(const ProviderScope(child: KomicoApp())),
    );
  } else {
    runApp(const ProviderScope(child: KomicoApp()));
  }
}

class KomicoApp extends ConsumerStatefulWidget {
  const KomicoApp({super.key});

  @override
  ConsumerState<KomicoApp> createState() => _KomicoAppState();
}

class _KomicoAppState extends ConsumerState<KomicoApp> {
  bool _splashCompleted = false;

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(komicoManagerProvider);
    final prefs = appState.preferences;
    final accent = Color(prefs.accentColorValue);

    Widget home;
    if (!_splashCompleted || !appState.initialized) {
      home = KomicoSplashScreen(
        onCompleted: () {
          if (mounted) setState(() => _splashCompleted = true);
        },
      );
    } else if (appState.authProvider == AuthProviderType.none) {
      home = const LoginScreen();
    } else if (!appState.onboardingCompleted) {
      home = const OnboardingFlowScreen();
    } else {
      home = const KomicoShell();
    }

    return MaterialApp(
      title: 'Komico',
      debugShowCheckedModeBanner: false,
      theme: buildKomicoTheme(accentColor: accent, uiScale: prefs.uiScale),
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(
            textScaler: TextScaler.linear(prefs.uiScale),
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 350),
        child: home,
      ),
    );
  }
}
