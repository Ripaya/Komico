import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/browse/browse_screen.dart';
import '../../features/detail/migration_wizard.dart';
import '../../features/detail/work_detail_screen.dart';
import '../../features/downloads/download_queue_screen.dart';
import '../../features/home/history_screen.dart';
import '../../features/home/home_screen.dart';
import '../../features/onboarding/onboarding_screen.dart';
import '../../features/reader/reader_screen.dart';
import '../../features/settings/settings_screen.dart';
import '../../features/shared/komara_cover.dart';
import '../../features/shelf/shelf_screen.dart';
import '../../features/shelf/update_errors_screen.dart';
import '../../features/social/clubs_screen.dart';
import '../../features/social/profile_sheet.dart';
import '../../features/social/stacks_screen.dart';
import '../state/komara_providers.dart';
import '../theme/komara_motion.dart';

/// Universal `komara://` Deep-Link Bus translator (Section 10 & Phase 5.1).
/// Translates `komara://work/<work_key>`, `komara://stack/<stack_id>`,
/// `komara://profile/<handle>`, and `komara://add-repo?url=<encoded_url>` into GoRouter paths.
abstract final class KomaraDeepLinkBus {
  static String? resolveRoute(Uri uri) {
    if (uri.scheme != 'komara') return null;
    final host = uri.host.toLowerCase();
    final seg = uri.pathSegments.isNotEmpty ? uri.pathSegments.first : '';
    return switch (host) {
      'work' when seg.isNotEmpty => '/work/${Uri.encodeComponent(seg)}',
      'stack' when seg.isNotEmpty => '/stack/${Uri.encodeComponent(seg)}',
      'profile' when seg.isNotEmpty => '/profile/${Uri.encodeComponent(seg)}',
      'add-repo' => '/browse',
      _ => null,
    };
  }
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final settings = ref.read(settingsProvider);
  final initialLocation =
      settings.onboardingCompleted ? settings.startTab : '/onboarding';

  return GoRouter(
    initialLocation: initialLocation,
    redirect: (context, state) {
      final uri = state.uri;
      if (uri.scheme == 'komara') {
        return KomaraDeepLinkBus.resolveRoute(uri) ?? '/home';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/onboarding',
        pageBuilder: (_, state) => buildKomaraPage(
          state: state,
          fadeOnly: true,
          child: const OnboardingScreen(),
        ),
      ),

      // STRICT 4-TAB TOP-LEVEL NAVIGATION (Constraint #5: Home, Shelf, Browse, Settings)
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return _KomaraShellScaffold(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home',
                builder: (_, __) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/shelf',
                builder: (_, __) => const ShelfScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/browse',
                builder: (_, __) => const BrowseScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/settings',
                builder: (_, __) => const SettingsScreen(),
              ),
            ],
          ),
        ],
      ),

      GoRoute(
        path: '/history',
        pageBuilder: (_, state) => buildKomaraPage(
          state: state,
          child: const HistoryScreen(),
        ),
      ),
      GoRoute(
        path: '/settings/:section',
        pageBuilder: (_, state) => buildKomaraPage(
          state: state,
          child: SettingsSectionScreen(
            section: state.pathParameters['section'] ?? 'general',
          ),
        ),
      ),
      GoRoute(
        path: '/work/:workKey',
        pageBuilder: (_, state) => buildKomaraPage(
          state: state,
          fadeOnly: true, // Lets Hero cover zoom shine without horizontal clash
          child: WorkDetailScreen(
            workKey: Uri.decodeComponent(state.pathParameters['workKey'] ?? ''),
          ),
        ),
      ),
      GoRoute(
        path: '/reader/:workKey/:unitId',
        pageBuilder: (_, state) => buildKomaraPage(
          state: state,
          fadeOnly: true,
          child: ReaderScreen(
            workKey: Uri.decodeComponent(state.pathParameters['workKey'] ?? ''),
            unitId: Uri.decodeComponent(state.pathParameters['unitId'] ?? ''),
          ),
        ),
      ),
      GoRoute(
        path: '/downloads',
        pageBuilder: (_, state) => buildKomaraPage(
          state: state,
          child: const DownloadQueueScreen(),
        ),
      ),
      GoRoute(
        path: '/update-errors',
        pageBuilder: (_, state) => buildKomaraPage(
          state: state,
          child: const UpdateErrorsScreen(),
        ),
      ),
      GoRoute(
        path: '/migrate/:workKey',
        pageBuilder: (_, state) => buildKomaraPage(
          state: state,
          child: MigrationWizardScreen(
            workKey: Uri.decodeComponent(state.pathParameters['workKey'] ?? ''),
          ),
        ),
      ),
      GoRoute(
        path: '/webview',
        pageBuilder: (_, state) => buildKomaraPage(
          state: state,
          child: KomaraWebViewScreen(
            initialUrl: state.uri.queryParameters['url'] ?? 'https://www.webtoons.com',
            sourceId: state.uri.queryParameters['sourceId'],
            title: state.uri.queryParameters['title'] ?? 'In-App WebView',
          ),
        ),
      ),
      GoRoute(
        path: '/profile/:handle',
        pageBuilder: (_, state) => buildKomaraPage(
          state: state,
          child: ProfileScreen(
            handle: Uri.decodeComponent(state.pathParameters['handle'] ?? 'reader'),
          ),
        ),
      ),
      GoRoute(
        path: '/stacks',
        pageBuilder: (_, state) => buildKomaraPage(
          state: state,
          child: const StacksScreen(),
        ),
      ),
      GoRoute(
        path: '/stack/:stackId',
        pageBuilder: (_, state) => buildKomaraPage(
          state: state,
          child: StacksScreen(
            stackId: Uri.decodeComponent(state.pathParameters['stackId'] ?? ''),
          ),
        ),
      ),
      GoRoute(
        path: '/clubs',
        pageBuilder: (_, state) => buildKomaraPage(
          state: state,
          child: const ClubsScreen(),
        ),
      ),
    ],
  );
});

class _KomaraShellScaffold extends StatelessWidget {
  final StatefulNavigationShell navigationShell;

  const _KomaraShellScaffold({required this.navigationShell});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.65)),
          ),
        ),
        child: NavigationBar(
          animationDuration: const Duration(milliseconds: 280),
          selectedIndex: navigationShell.currentIndex,
          onDestinationSelected: (idx) {
            if (idx != navigationShell.currentIndex) {
              HapticFeedback.selectionClick();
            }
            navigationShell.goBranch(
              idx,
              initialLocation: idx == navigationShell.currentIndex,
            );
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: 'Home',
            ),
            NavigationDestination(
              icon: Icon(Icons.collections_bookmark_outlined),
              selectedIcon: Icon(Icons.collections_bookmark_rounded),
              label: 'Shelf',
            ),
            NavigationDestination(
              icon: Icon(Icons.explore_outlined),
              selectedIcon: Icon(Icons.explore_rounded),
              label: 'Browse',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings_rounded),
              label: 'Settings',
            ),
          ],
        ),
      ),
    );
  }
}
