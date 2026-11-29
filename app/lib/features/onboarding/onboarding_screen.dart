import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/database/models.dart';
import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';
import '../../core/theme/komara_motion.dart';
import '../shared/komara_components.dart';

/// Proper 4-Stage Editorial Ink First-Run Onboarding (`/onboarding`).
/// Stage 0: Welcome (Geometric Komara "K" constellation mark + core promise)
/// Stage 1: Reading Canvas (2x2 live miniature surface previews + Material You)
/// Stage 2: Trackers (Optional AniList / MAL 2-way sync)
/// Stage 3: Start Your Library (Local Vault direct folder pick, Legal Accounts, Opt-In Repos)
/// Always skippable in 1 tap and designed to complete in under 30 seconds.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const int _pageCount = 4;
  late final PageController _pageCtrl;
  int _step = 0;

  @override
  void initState() {
    super.initState();
    _pageCtrl = PageController();
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  Future<void> _goToStep(int next) async {
    final target = next.clamp(0, _pageCount - 1);
    HapticFeedback.selectionClick();
    setState(() => _step = target);
    await _pageCtrl.animateToPage(
      target,
      duration: const Duration(milliseconds: 340),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _finish({String destination = '/home'}) async {
    HapticFeedback.lightImpact();
    await ref
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(onboardingCompleted: true));
    if (mounted) context.go(destination);
  }

  Future<void> _pickLocalVaultFromOnboarding() async {
    final path = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Select Local CBZ / PDF Vault Folder',
    );
    if (path == null) return;
    final dir = Directory(path);
    final local = ref.read(localVaultSourceProvider);
    await local.setVaultDirectory(dir);
    final page = await local.getPopular(1);
    final db = ref.read(databaseProvider);
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final item in page.items) {
      final detail = await local.getWorkDetail(item.url);
      final workKey = 'local:${item.url.hashCode}';
      await db.upsertWork(
        WorkRecord(
          workKey: workKey,
          title: detail.title,
          medium: WorkMedium.manga,
          status: detail.status,
          synopsis: detail.synopsis,
          author: detail.author,
          artist: detail.artist,
          genres: detail.genres,
          sourceId: 'local_vault',
          sourceUrl: item.url,
          inShelf: true,
          addedAt: now,
          updatedAt: now,
        ),
      );
    }
    ref.read(libraryRefreshTickProvider.notifier).state++;
    await _finish(destination: '/shelf');
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    final isLast = _step == _pageCount - 1;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // Optically balanced top bar: subtle brand mark + capsule progress + Skip
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
              child: Row(
                children: [
                  const KomaraBrandMark(size: 30),
                  const SizedBox(width: 12),
                  // Geometric morphing capsule step indicator
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: List.generate(_pageCount, (i) {
                      final active = i == _step;
                      final done = i < _step;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOutCubic,
                        height: 5,
                        width: active ? 26 : 8,
                        margin: const EdgeInsets.only(right: 6),
                        decoration: BoxDecoration(
                          color: active
                              ? scheme.primary
                              : (done
                                  ? scheme.primary.withValues(alpha: 0.45)
                                  : scheme.outlineVariant),
                          borderRadius: KomaraRadii.pillBorder,
                        ),
                      );
                    }),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: _finish,
                    child: Text(
                      'Skip',
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                  ),
                ],
              ),
            ),

            // Fluid PageView
            Expanded(
              child: PageView(
                controller: _pageCtrl,
                onPageChanged: (idx) => setState(() => _step = idx),
                children: [
                  const _WelcomeStage(),
                  _CanvasStage(
                    dynamicColor: settings.dynamicColor,
                    themeMode: settings.themeMode,
                    onSelectDynamic: (v) {
                      HapticFeedback.selectionClick();
                      notifier.update((s) => s.copyWith(dynamicColor: v));
                    },
                    onSelectTheme: (m) {
                      HapticFeedback.selectionClick();
                      notifier.update((s) => s.copyWith(themeMode: m));
                    },
                  ),
                  _TrackersStage(
                    onOpenSyncHub: () => _finish(destination: '/settings/data_sync'),
                  ),
                  _ContentStage(
                    onPickLocalVault: _pickLocalVaultFromOnboarding,
                    onFinishToBrowse: () => _finish(destination: '/browse'),
                  ),
                ],
              ),
            ),

            // Thumb-zone geometric navigation bar (Fitts's Law)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Row(
                children: [
                  AnimatedOpacity(
                    opacity: _step > 0 ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 180),
                    child: IgnorePointer(
                      ignoring: _step == 0,
                      child: OutlinedButton(
                        onPressed: () => _goToStep(_step - 1),
                        child: const Text('Back'),
                      ),
                    ),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () {
                      if (!isLast) {
                        _goToStep(_step + 1);
                      } else {
                        _finish();
                      }
                    },
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      child: Row(
                        key: ValueKey(isLast),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(isLast ? 'Start Reading' : 'Continue'),
                          const SizedBox(width: 6),
                          Icon(
                            isLast
                                ? Icons.check_rounded
                                : Icons.arrow_forward_rounded,
                            size: 18,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Stage 0: Quiet editorial welcome with geometric emblem and 3 concise guarantees.
class _WelcomeStage extends StatelessWidget {
  const _WelcomeStage();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),
          // Geometric architectural emblem centerpiece
          KomaraEntrance(
            index: 0,
            child: Center(
              child: Container(
                width: 112,
                height: 112,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(color: scheme.outlineVariant),
                ),
                alignment: Alignment.center,
                child: const KomaraBrandMark(size: 68),
              ),
            ),
          ),
          const SizedBox(height: 28),
          KomaraEntrance(
            index: 1,
            child: Center(
              child: Text(
                'Komara',
                style: theme.textTheme.displayLarge?.copyWith(letterSpacing: -1.0),
              ),
            ),
          ),
          const SizedBox(height: 8),
          KomaraEntrance(
            index: 2,
            child: Center(
              child: Text(
                'An offline-first editorial sanctuary for manga, manhwa, webtoons, and comics.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          const SizedBox(height: 28),
          const KomaraEntrance(
            index: 3,
            child: KomaraGroupedSection(
              margin: EdgeInsets.zero,
              dividerIndent: 60,
              children: [
                ListTile(
                  leading: KomaraIconBadge(icon: Icons.bolt_rounded),
                  title: Text('Offline-First Speed'),
                  subtitle: Text('Instant local SQLite shelf, history, and lossless backups'),
                ),
                ListTile(
                  leading: KomaraIconBadge(icon: Icons.auto_stories_outlined),
                  title: Text('Dual-Engine Reader'),
                  subtitle: Text('Auto-detects Webtoon strips, RTL manga, and spreads'),
                ),
                ListTile(
                  leading: KomaraIconBadge(icon: Icons.verified_user_outlined),
                  title: Text('Clean & Sovereign'),
                  subtitle: Text('Zero ads, zero trackers, and 100% opt-in extensions'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Stage 1: Live 2x2 geometric canvas preview grid + Material You switch.
class _CanvasStage extends StatelessWidget {
  final bool dynamicColor;
  final KomaraThemeMode themeMode;
  final ValueChanged<bool> onSelectDynamic;
  final ValueChanged<KomaraThemeMode> onSelectTheme;

  const _CanvasStage({
    required this.dynamicColor,
    required this.themeMode,
    required this.onSelectDynamic,
    required this.onSelectTheme,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final canvases = [
      (
        mode: KomaraThemeMode.obsidianDark,
        name: 'Obsidian',
        caption: 'Soft dark ink',
        bg: KomaraColors.surfaceObsidian,
        card: KomaraColors.surfaceObsidianElevated,
        ink: KomaraColors.onSurfaceSoft,
      ),
      (
        mode: KomaraThemeMode.amoledBlack,
        name: 'AMOLED',
        caption: 'True pure black',
        bg: KomaraColors.surfaceAmoled,
        card: KomaraColors.surfaceAmoledElevated,
        ink: KomaraColors.onSurfaceSoft,
      ),
      (
        mode: KomaraThemeMode.warmPaperLight,
        name: 'Warm Paper',
        caption: 'Archival daylight',
        bg: KomaraColors.surfacePaper,
        card: KomaraColors.surfacePaperElevated,
        ink: KomaraColors.onPaperInk,
      ),
      (
        mode: KomaraThemeMode.system,
        name: 'System',
        caption: 'Matches device',
        bg: const Color(0xFF232734),
        card: const Color(0xFF323748),
        ink: KomaraColors.onSurfaceSoft,
      ),
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Choose your reading canvas', style: theme.textTheme.displayMedium),
          const SizedBox(height: 6),
          Text(
            'Tuned to eliminate late-night halation while keeping contrast crisp.',
            style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 20),

          // Optically balanced 2x2 miniature preview grid
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 1.08,
            ),
            itemCount: canvases.length,
            itemBuilder: (context, idx) {
              final c = canvases[idx];
              final selected = themeMode == c.mode;
              return KomaraPressScale(
                onTap: () => onSelectTheme(c.mode),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    borderRadius: KomaraRadii.cardBorder,
                    border: Border.all(
                      color: selected ? scheme.primary : scheme.outlineVariant,
                      width: selected ? 2 : 1,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Mini visual surface preview
                      Expanded(
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: c.bg,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: c.ink.withValues(alpha: 0.12),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 24,
                                    height: 5,
                                    decoration: BoxDecoration(
                                      color: c.ink.withValues(alpha: 0.78),
                                      borderRadius: KomaraRadii.pillBorder,
                                    ),
                                  ),
                                  const Spacer(),
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: const BoxDecoration(
                                      color: KomaraColors.primaryVermilion,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Expanded(
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Container(
                                        decoration: BoxDecoration(
                                          color: c.card,
                                          borderRadius: BorderRadius.circular(5),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    Expanded(
                                      child: Container(
                                        decoration: BoxDecoration(
                                          color: c.card,
                                          borderRadius: BorderRadius.circular(5),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    Expanded(
                                      child: Container(
                                        decoration: BoxDecoration(
                                          color: c.card,
                                          borderRadius: BorderRadius.circular(5),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(c.name, style: theme.textTheme.titleSmall),
                                Text(c.caption, style: theme.textTheme.labelSmall),
                              ],
                            ),
                          ),
                          AnimatedScale(
                            scale: selected ? 1.0 : 0.0,
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOutBack,
                            child: Icon(
                              Icons.check_circle_rounded,
                              size: 20,
                              color: scheme.primary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),

          const SizedBox(height: 16),
          KomaraGroupedSection(
            margin: EdgeInsets.zero,
            children: [
              SwitchListTile(
                secondary: const KomaraIconBadge(icon: Icons.wallpaper_rounded),
                value: dynamicColor,
                onChanged: onSelectDynamic,
                title: const Text('Material You Dynamic Color'),
                subtitle: const Text('Adapt accents from your Android 12+ wallpaper'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Stage 2: Optional 2-way tracker connectors.
class _TrackersStage extends StatelessWidget {
  final VoidCallback onOpenSyncHub;

  const _TrackersStage({required this.onOpenSyncHub});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Sync your trackers', style: theme.textTheme.displayMedium),
          const SizedBox(height: 6),
          Text(
            'Optional 2-way progress sync with rate-limit protection, or stay 100% local.',
            style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 22),
          KomaraGroupedSection(
            margin: EdgeInsets.zero,
            dividerIndent: 68,
            children: [
              ListTile(
                leading: const KomaraIconBadge(icon: Icons.sync_rounded, highlight: true),
                title: const Text('AniList'),
                subtitle: const Text('GraphQL v2 PKCE · 1-click import preview'),
                trailing: OutlinedButton(
                  onPressed: onOpenSyncHub,
                  child: const Text('Connect'),
                ),
              ),
              ListTile(
                leading: const KomaraIconBadge(icon: Icons.auto_awesome_mosaic_outlined),
                title: const Text('MyAnimeList'),
                subtitle: const Text('API v2 PKCE · Jikan metadata fallback'),
                trailing: OutlinedButton(
                  onPressed: onOpenSyncHub,
                  child: const Text('Connect'),
                ),
              ),
              ListTile(
                leading: const KomaraIconBadge(icon: Icons.restore_rounded),
                title: const Text('Import Existing Backup'),
                subtitle: const Text('Mihon .tachibk, MAL XML, Kenmei & LoCG CSV'),
                trailing: OutlinedButton(
                  onPressed: onOpenSyncHub,
                  child: const Text('Import'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Stage 3: Clean Default State content onboarding (Local Vault, Legal Accounts, Opt-In Repos).
class _ContentStage extends StatelessWidget {
  final VoidCallback onPickLocalVault;
  final VoidCallback onFinishToBrowse;

  const _ContentStage({
    required this.onPickLocalVault,
    required this.onFinishToBrowse,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Bring your library', style: theme.textTheme.displayMedium),
          const SizedBox(height: 6),
          Text(
            'Komara ships clean with zero pre-installed repositories. Pick how you want to begin.',
            style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 22),
          KomaraGroupedSection(
            margin: EdgeInsets.zero,
            dividerIndent: 68,
            children: [
              ListTile(
                leading: const KomaraIconBadge(icon: Icons.folder_zip_outlined, highlight: true),
                title: const Text('Local Vault (CBZ / ZIP / PDF)'),
                subtitle: const Text('Index an on-device folder with ComicInfo.xml & .nomedia'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: onPickLocalVault,
              ),
              ListTile(
                leading: const KomaraIconBadge(
                  icon: Icons.verified_outlined,
                  color: KomaraColors.tertiaryAmber,
                ),
                title: const Text('Official Legal Accounts'),
                subtitle: const Text('WEBTOON, MANGA Plus, VIZ, Tapas · Keystore cookies'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: onFinishToBrowse,
              ),
              ListTile(
                leading: const KomaraIconBadge(icon: Icons.extension_outlined),
                title: const Text('Opt-In Extension Repositories'),
                subtitle: const Text('Enable runtime & add index.json / index.min.json later'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: onFinishToBrowse,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
