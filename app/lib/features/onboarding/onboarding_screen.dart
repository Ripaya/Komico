import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';

/// 3-Step Skippable First-Run Onboarding (Section 4.2 A — 30 Seconds).
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  int _step = 0;

  Future<void> _finish({String destination = '/home'}) async {
    await ref.read(settingsProvider.notifier).update((s) => s.copyWith(onboardingCompleted: true));
    if (mounted) context.go(destination);
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Komara'),
        actions: [
          TextButton(
            onPressed: _finish,
            child: const Text('Skip'),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Progress indicator
              Row(
                children: List.generate(
                  3,
                  (i) => Expanded(
                    child: Container(
                      height: 4,
                      margin: EdgeInsets.only(right: i < 2 ? 8 : 0),
                      decoration: BoxDecoration(
                        color: i <= _step
                            ? KomaraColors.primaryVermilion
                            : Theme.of(context).colorScheme.outlineVariant,
                        borderRadius: KomaraRadii.pillBorder,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Expanded(
                child: switch (_step) {
                  0 => _ThemeStep(
                      dynamicColor: settings.dynamicColor,
                      themeMode: settings.themeMode,
                      onSelectDynamic: (v) => notifier.update((s) => s.copyWith(dynamicColor: v)),
                      onSelectTheme: (m) => notifier.update((s) => s.copyWith(themeMode: m)),
                    ),
                  1 => const _TrackersStep(),
                  _ => _ContentSetupStep(
                      onFinishToBrowse: () => _finish(destination: '/browse'),
                    ),
                },
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  if (_step > 0)
                    OutlinedButton(
                      onPressed: () => setState(() => _step--),
                      child: const Text('Back'),
                    ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () {
                      if (_step < 2) {
                        setState(() => _step++);
                      } else {
                        _finish();
                      }
                    },
                    child: Text(_step < 2 ? 'Continue' : 'Start Reading'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ThemeStep extends StatelessWidget {
  final bool dynamicColor;
  final KomaraThemeMode themeMode;
  final ValueChanged<bool> onSelectDynamic;
  final ValueChanged<KomaraThemeMode> onSelectTheme;

  const _ThemeStep({
    required this.dynamicColor,
    required this.themeMode,
    required this.onSelectDynamic,
    required this.onSelectTheme,
  });

  @override
  Widget build(BuildContext context) {
    final options = [
      (KomaraThemeMode.obsidianDark, 'Obsidian Dark', 'Soft #111216 canvas for late-night reading', KomaraColors.surfaceObsidian),
      (KomaraThemeMode.amoledBlack, 'AMOLED Pure Black', 'True #000000 OLED contrast', KomaraColors.surfaceAmoled),
      (KomaraThemeMode.warmPaperLight, 'Warm Paper Light', 'Archival #FAF8F5 ink-on-paper look', KomaraColors.surfacePaper),
      (KomaraThemeMode.system, 'Follow System', 'Adapts automatically with device theme', KomaraColors.secondarySlate),
    ];

    return ListView(
      children: [
        Text('Pick your reading canvas', style: Theme.of(context).textTheme.displayMedium),
        const SizedBox(height: 8),
        Text(
          'Editorial Ink pairs high-legibility surfaces with optional Android 12+ Material You dynamic color.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 20),
        SwitchListTile(
          value: dynamicColor,
          onChanged: onSelectDynamic,
          title: const Text('Material You Dynamic Color'),
          subtitle: const Text('Derive accent palette from your wallpaper'),
        ),
        const SizedBox(height: 12),
        ...options.map((opt) {
          final selected = themeMode == opt.$1;
          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: ListTile(
              leading: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: opt.$4,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: KomaraColors.primaryVermilion, width: selected ? 2.5 : 1),
                ),
              ),
              title: Text(opt.$2),
              subtitle: Text(opt.$3),
              trailing: selected
                  ? const Icon(Icons.check_circle_rounded, color: KomaraColors.primaryVermilion)
                  : null,
              onTap: () => onSelectTheme(opt.$1),
            ),
          );
        }),
      ],
    );
  }
}

class _TrackersStep extends StatelessWidget {
  const _TrackersStep();

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        Text('Connect trackers (Optional)', style: Theme.of(context).textTheme.displayMedium),
        const SizedBox(height: 8),
        Text(
          'Sync your reading progress 2-way with AniList or MyAnimeList, or stay 100% offline in local SQLite.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 20),
        Card(
          child: ListTile(
            leading: const Icon(Icons.sync_rounded, color: KomaraColors.primaryVermilion),
            title: const Text('AniList (GraphQL v2 PKCE)'),
            subtitle: const Text('Auto-throttled sync + 1-click import preview'),
            trailing: OutlinedButton(
              onPressed: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Configure AniList OAuth in Settings -> Data & Sync.')),
                );
              },
              child: const Text('Connect'),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Card(
          child: ListTile(
            leading: const Icon(Icons.auto_awesome_mosaic_outlined, color: KomaraColors.secondarySlate),
            title: const Text('MyAnimeList (API v2 PKCE)'),
            subtitle: const Text('2-way list updates + Jikan metadata fallback'),
            trailing: OutlinedButton(
              onPressed: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Configure MAL OAuth in Settings -> Data & Sync.')),
                );
              },
              child: const Text('Connect'),
            ),
          ),
        ),
      ],
    );
  }
}

class _ContentSetupStep extends StatelessWidget {
  final VoidCallback onFinishToBrowse;
  const _ContentSetupStep({required this.onFinishToBrowse});

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        Text('Choose how to start', style: Theme.of(context).textTheme.displayMedium),
        const SizedBox(height: 8),
        Text(
          'Komara ships clean with zero pre-installed extension repositories. Bring your own local files, legal accounts, or opt-in repos.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 20),
        Card(
          child: ListTile(
            leading: const Icon(Icons.folder_zip_outlined, color: KomaraColors.primaryVermilion),
            title: const Text('Local Vault (CBZ / CBR / ZIP / PDF)'),
            subtitle: const Text('Pick an on-device folder with ComicInfo.xml & .nomedia support'),
            onTap: onFinishToBrowse,
          ),
        ),
        const SizedBox(height: 10),
        Card(
          child: ListTile(
            leading: const Icon(Icons.verified_outlined, color: KomaraColors.tertiaryAmber),
            title: const Text('Legal Accounts (WEBTOON, MANGA Plus, VIZ, Tapas)'),
            subtitle: const Text('Sign in via sandboxed WebView with Keystore-encrypted cookies'),
            onTap: onFinishToBrowse,
          ),
        ),
        const SizedBox(height: 10),
        Card(
          child: ListTile(
            leading: const Icon(Icons.extension_outlined, color: KomaraColors.secondarySlate),
            title: const Text('Opt-In Extension Repositories'),
            subtitle: const Text('Enable runtime & add index.json / index.min.json later in Browse -> Repos'),
            onTap: onFinishToBrowse,
          ),
        ),
      ],
    );
  }
}
