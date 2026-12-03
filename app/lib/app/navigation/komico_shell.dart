import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../modules/browser/browse_screen.dart';
import '../../modules/manager/manager_providers.dart';
import '../../modules/settings/settings_screen.dart';
import '../../screens/clips/clips_screen.dart';
import '../../screens/home/home_screen.dart';
import '../theme/komico_theme.dart';
import 'floating_nav_bar.dart';

/// Main 4-tab application shell wiring Home, Clips [Alpha], Browse, and Settings
/// behind the floating glass capsule navbar.
class KomicoShell extends ConsumerStatefulWidget {
  const KomicoShell({super.key});

  @override
  ConsumerState<KomicoShell> createState() => _KomicoShellState();
}

class _KomicoShellState extends ConsumerState<KomicoShell> {
  int _tabIndex = 0;

  void _jumpToBrowseSearch([String? prefillQuery]) {
    if (prefillQuery != null && prefillQuery.trim().isNotEmpty) {
      ref.read(pendingGlobalSearchProvider.notifier).state = prefillQuery.trim();
    }
    ref.read(browseSubTabProvider.notifier).state = 0;
    setState(() => _tabIndex = 2);
  }

  void _openRepositoriesTab() {
    ref.read(browseSubTabProvider.notifier).state = 2;
    setState(() => _tabIndex = 2);
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(komicoManagerProvider.select((s) => s.preferences));
    final accent = Color(prefs.accentColorValue);

    return Scaffold(
      backgroundColor: KomicoPalette.canvas,
      extendBody: true,
      body: KomicoAmbientBackground(
        showGlow: _tabIndex != 1, // Clips is full-screen vertical video
        child: IndexedStack(
          index: _tabIndex,
          children: [
            HomeScreen(onJumpToBrowseSearch: () => _jumpToBrowseSearch()),
            ClipsScreen(
              isActive: _tabIndex == 1,
              onReadNow: (seriesTitle) => _jumpToBrowseSearch(seriesTitle),
            ),
            const BrowseScreen(),
            SettingsScreen(onOpenRepositories: _openRepositoriesTab),
          ],
        ),
      ),
      bottomNavigationBar: KomicoFloatingNavBar(
        currentIndex: _tabIndex,
        accentColor: accent,
        blurSigma: prefs.glassBlurSigma,
        onSelected: (index) => setState(() => _tabIndex = index),
      ),
    );
  }
}
