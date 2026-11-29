import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/database/models.dart';
import '../../core/extensions/bridge_adapter.dart';
import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';
import '../shared/komara_components.dart';
import '../shared/komara_cover.dart';
import 'data_sync_matrix_screen.dart';
import 'privacy_screen.dart';

/// Tab 4: Settings Hub (`/settings` — Section 4.2 F).
/// Organized into 3 optically balanced grouped editorial sections with quiet tonal icons
/// (preserving Von Restorff restraint by avoiding repetitive loud cards).
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);

    Widget buildRow(String route, String title, String subtitle, IconData icon) {
      return ListTile(
        leading: KomaraIconBadge(icon: icon),
        title: Text(title),
        subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: const Icon(Icons.chevron_right_rounded, size: 20),
        onTap: () => context.push('/settings/$route'),
      );
    }

    return Scaffold(
      appBar: buildKomaraAppBar(
        context: context,
        incognito: settings.incognitoMode,
        title: const Text('Settings'),
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const KomaraGroupLabel('Reading & Experience', padding: EdgeInsets.fromLTRB(20, 12, 20, 8)),
          KomaraGroupedSection(
            dividerIndent: 68,
            children: [
              buildRow(
                'appearance',
                'Appearance',
                '${settings.themeMode.name} · Dynamic Color ${settings.dynamicColor ? 'On' : 'Off'}',
                Icons.palette_outlined,
              ),
              buildRow(
                'reader',
                'Reader',
                '${settings.defaultReaderMode.label} · ${settings.tapZonePreset.label} tap zones',
                Icons.chrome_reader_mode_outlined,
              ),
              buildRow(
                'general',
                'General',
                'Start tab (${settings.startTab}) · Onboarding & behavior',
                Icons.tune_rounded,
              ),
            ],
          ),

          const KomaraGroupLabel('Library & Sources'),
          KomaraGroupedSection(
            dividerIndent: 68,
            children: [
              buildRow(
                'shelf',
                'Shelf & Library',
                'Updates ${settings.backgroundUpdateFreq} · Smart skip rules',
                Icons.collections_bookmark_outlined,
              ),
              buildRow(
                'browse',
                'Browse & Extensions',
                settings.extensionsOptedIn ? 'Opt-in runtime enabled' : 'Clean default (disabled)',
                Icons.extension_outlined,
              ),
              buildRow(
                'downloads',
                'Downloads',
                '${settings.concurrentPages} concurrent · Download Ahead ${settings.downloadAheadCount}',
                Icons.download_outlined,
              ),
            ],
          ),

          const KomaraGroupLabel('Account, Privacy & System'),
          KomaraGroupedSection(
            dividerIndent: 68,
            children: [
              buildRow(
                'privacy',
                'Privacy & Security',
                '${settings.incognitoMode ? 'Incognito On · ' : ''}DoH ${settings.dohProvider.label}',
                Icons.shield_outlined,
              ),
              buildRow(
                'data_sync',
                'Data & Sync',
                'Trackers, Policy Matrix, .tachibk & ZIP backups',
                Icons.sync_alt_rounded,
              ),
              buildRow(
                'social',
                'Social Controls',
                settings.hideAllSocialUi
                    ? 'All social UI hidden'
                    : (settings.sovereignHandle != null
                        ? '@${settings.sovereignHandle}'
                        : 'Guest read-only'),
                Icons.forum_outlined,
              ),
              buildRow(
                'about',
                'About Komara',
                'v1.0.0 · Legal safe harbor & open-source licenses',
                Icons.info_outline_rounded,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Settings Sub-Screen Router (`/settings/:section`).
class SettingsSectionScreen extends ConsumerWidget {
  final String section;

  const SettingsSectionScreen({super.key, required this.section});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return switch (section) {
      'data_sync' => const DataSyncMatrixScreen(),
      'privacy' => const PrivacySettingsScreen(),
      'appearance' => const _AppearanceSettingsView(),
      'reader' => const _ReaderSettingsView(),
      'downloads' => const _DownloadsSettingsView(),
      'social' => const _SocialSettingsView(),
      'about' => const _AboutSettingsView(),
      _ => _GenericSettingsView(section: section),
    };
  }
}

class _AppearanceSettingsView extends ConsumerWidget {
  const _AppearanceSettingsView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);

    return Scaffold(
      appBar: AppBar(title: const Text('Appearance')),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const KomaraGroupLabel('Canvas & Color', padding: EdgeInsets.fromLTRB(20, 12, 20, 8)),
          KomaraGroupedSection(
            dividerIndent: 16,
            children: [
              SwitchListTile(
                title: const Text('Android 12+ Dynamic Color'),
                subtitle: const Text('Derive tonal accent palette from wallpaper'),
                value: s.dynamicColor,
                onChanged: (v) => n.update((st) => st.copyWith(dynamicColor: v)),
              ),
              ListTile(
                title: const Text('Theme Surface'),
                trailing: DropdownButton<KomaraThemeMode>(
                  underline: const SizedBox.shrink(),
                  value: s.themeMode,
                  items: const [
                    DropdownMenuItem(value: KomaraThemeMode.obsidianDark, child: Text('Obsidian Dark')),
                    DropdownMenuItem(value: KomaraThemeMode.amoledBlack, child: Text('AMOLED Black')),
                    DropdownMenuItem(value: KomaraThemeMode.warmPaperLight, child: Text('Warm Paper')),
                    DropdownMenuItem(value: KomaraThemeMode.system, child: Text('System')),
                  ],
                  onChanged: (v) {
                    if (v != null) n.update((st) => st.copyWith(themeMode: v));
                  },
                ),
              ),
              SwitchListTile(
                title: const Text('Cover-Derived Tonal Accent'),
                subtitle: const Text('Tint Series Detail headers while clamping WCAG AA >= 4.5:1'),
                value: s.coverDerivedAccent,
                onChanged: (v) => n.update((st) => st.copyWith(coverDerivedAccent: v)),
              ),
            ],
          ),
          const KomaraGroupLabel('Motion'),
          KomaraGroupedSection(
            dividerIndent: 16,
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Motion Speed', style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: 10),
                    KomaraSegmentedBar<MotionSpeed>(
                      segments: const [
                        (MotionSpeed.normal, 'Normal'),
                        (MotionSpeed.fast, 'Fast'),
                        (MotionSpeed.reduced, 'Reduced'),
                      ],
                      selected: s.motionSpeed,
                      onChanged: (v) => n.update((st) => st.copyWith(motionSpeed: v)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ReaderSettingsView extends ConsumerWidget {
  const _ReaderSettingsView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);

    return Scaffold(
      appBar: AppBar(title: const Text('Reader')),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const KomaraGroupLabel('Engine & Layout', padding: EdgeInsets.fromLTRB(20, 12, 20, 8)),
          KomaraGroupedSection(
            dividerIndent: 16,
            children: [
              SwitchListTile(
                title: const Text('Smart Auto-Detection'),
                subtitle: const Text('Picks Webtoon for tall strips (>2.2), RTL for Manga, LTR for Comics'),
                value: s.smartReaderAutoDetect,
                onChanged: (v) => n.update((st) => st.copyWith(smartReaderAutoDetect: v)),
              ),
              ListTile(
                title: const Text('Default Reading Mode'),
                trailing: DropdownButton<ReaderMode>(
                  underline: const SizedBox.shrink(),
                  value: s.defaultReaderMode,
                  items: ReaderMode.values
                      .map((m) => DropdownMenuItem(value: m, child: Text(m.label)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) n.update((st) => st.copyWith(defaultReaderMode: v));
                  },
                ),
              ),
              SwitchListTile(
                title: const Text('Webtoon Auto-Crop Borders'),
                value: s.webtoonAutoCrop,
                onChanged: (v) => n.update((st) => st.copyWith(webtoonAutoCrop: v)),
              ),
            ],
          ),
          const KomaraGroupLabel('Controls & Comfort'),
          KomaraGroupedSection(
            dividerIndent: 16,
            children: [
              SwitchListTile(
                title: const Text('Hardware Volume-Key Page Turns'),
                value: s.volumeKeyTurns,
                onChanged: (v) => n.update((st) => st.copyWith(volumeKeyTurns: v)),
              ),
              SwitchListTile(
                title: const Text('Keep Screen On While Reading'),
                value: s.keepScreenOn,
                onChanged: (v) => n.update((st) => st.copyWith(keepScreenOn: v)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DownloadsSettingsView extends ConsumerWidget {
  const _DownloadsSettingsView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);

    return Scaffold(
      appBar: AppBar(title: const Text('Downloads')),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const KomaraGroupLabel('Queue & Policies', padding: EdgeInsets.fromLTRB(20, 12, 20, 8)),
          KomaraGroupedSection(
            dividerIndent: 16,
            children: [
              ListTile(
                leading: const KomaraIconBadge(icon: Icons.queue_rounded, highlight: true),
                title: const Text('Open Download Queue'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => context.push('/downloads'),
              ),
              SwitchListTile(
                title: const Text('Wi-Fi Only Downloads'),
                value: s.wifiOnlyDownloads,
                onChanged: (v) => n.update((st) => st.copyWith(wifiOnlyDownloads: v)),
              ),
              ListTile(
                title: Text('Concurrent Page Downloads (${s.concurrentPages})'),
                subtitle: Slider(
                  value: s.concurrentPages.toDouble(),
                  min: 1,
                  max: 8,
                  divisions: 7,
                  onChanged: (v) => n.update((st) => st.copyWith(concurrentPages: v.round())),
                ),
              ),
              ListTile(
                title: Text('Download Ahead (${s.downloadAheadCount} chapters)'),
                subtitle: Slider(
                  value: s.downloadAheadCount.toDouble(),
                  min: 0,
                  max: 10,
                  divisions: 10,
                  onChanged: (v) => n.update((st) => st.copyWith(downloadAheadCount: v.round())),
                ),
              ),
              SwitchListTile(
                title: const Text('Save Chapters as .cbz Archives'),
                subtitle: const Text('Disable to store raw image folders'),
                value: s.downloadAsCbz,
                onChanged: (v) => n.update((st) => st.copyWith(downloadAsCbz: v)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SocialSettingsView extends ConsumerWidget {
  const _SocialSettingsView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);

    return Scaffold(
      appBar: AppBar(title: const Text('Social Controls')),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const KomaraGroupLabel('Visibility', padding: EdgeInsets.fromLTRB(20, 12, 20, 8)),
          KomaraGroupedSection(
            dividerIndent: 16,
            children: [
              SwitchListTile(
                title: const Text('Hide All Social UI Completely'),
                subtitle: const Text('Removes comments, stacks, clips, and clubs across the app'),
                value: s.hideAllSocialUi,
                onChanged: (v) => n.update((st) => st.copyWith(hideAllSocialUi: v)),
              ),
              SwitchListTile(
                title: const Text('Blur Spoiler Comments by Default'),
                value: s.defaultBlurSpoilers,
                onChanged: (v) => n.update((st) => st.copyWith(defaultBlurSpoilers: v)),
              ),
              SwitchListTile(
                title: const Text('Show Following Activity on Home'),
                value: s.showFollowingStripOnHome,
                onChanged: (v) => n.update((st) => st.copyWith(showFollowingStripOnHome: v)),
              ),
            ],
          ),
          const KomaraGroupLabel('Sovereign Identity'),
          KomaraGroupedSection(
            children: [
              ListTile(
                leading: const KomaraIconBadge(
                  icon: Icons.key_rounded,
                  color: KomaraColors.tertiaryAmber,
                ),
                title: Text(
                  s.sovereignHandle != null
                      ? '@${s.sovereignHandle}'
                      : 'Create Sovereign @handle',
                ),
                subtitle: const Text(
                  'Ed25519 key stored in Keystore/Keychain with AES-256-GCM Gist recovery.',
                ),
                trailing: FilledButton.tonal(
                  onPressed: () async {
                    final kp = await ref.read(ed25519SignerProvider).generateAndStoreKeyPair();
                    final handleCtrl =
                        TextEditingController(text: s.sovereignHandle ?? 'komara_reader');
                    if (!context.mounted) return;
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Register Sovereign @handle'),
                        content: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TextField(
                              controller: handleCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Handle (^[a-z0-9_]{3,20}\$)',
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Ed25519 Public Key:\n${kp.publicKeyBase64.substring(0, 24)}...',
                              style: Theme.of(ctx).textTheme.labelSmall,
                            ),
                          ],
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Save'),
                          ),
                        ],
                      ),
                    );
                    if (ok == true) {
                      final clean = handleCtrl.text.trim().toLowerCase();
                      if (RegExp(r'^[a-z0-9_]{3,20}$').hasMatch(clean)) {
                        await n.update((st) => st.copyWith(sovereignHandle: clean));
                        ref.read(gistVaultServiceProvider).handle = clean;
                      }
                    }
                  },
                  child: const Text('Setup'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AboutSettingsView extends StatelessWidget {
  const _AboutSettingsView();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('About Komara')),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: KomaraRadii.cardBorder,
              border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.7)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const KomaraBrandMark(size: 46),
                    const SizedBox(width: 14),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Komara', style: Theme.of(context).textTheme.headlineSmall),
                        Text(
                          'v1.0.0 · ${kAllowExtensionRuntime ? 'GitHub Flavor' : 'Play Store Clean'}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'Legal Safe Harbor: Komara is an open-source sequential art reader, metadata organizer, and community tracker. It never hosts, bundles, or redistributes copyrighted chapters or third-party extensions, and ships with zero pre-installed extension repositories.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: () => showLicensePage(
                        context: context,
                        applicationName: 'Komara',
                        applicationVersion: '1.0.0',
                      ),
                      child: const Text('Open-Source Licenses'),
                    ),
                    OutlinedButton(
                      onPressed: () => context.push('/onboarding'),
                      child: const Text('Replay Onboarding'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GenericSettingsView extends ConsumerWidget {
  final String section;
  const _GenericSettingsView({required this.section});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);

    final title = switch (section) {
      'general' => 'General',
      'shelf' => 'Shelf & Library',
      'browse' => 'Browse & Extensions',
      _ => section.toUpperCase(),
    };

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.only(top: 12, bottom: 32),
        children: [
          if (section == 'general')
            KomaraGroupedSection(
              dividerIndent: 16,
              children: [
                ListTile(
                  title: const Text('Start Tab'),
                  trailing: DropdownButton<String>(
                    underline: const SizedBox.shrink(),
                    value: s.startTab,
                    items: const [
                      DropdownMenuItem(value: '/home', child: Text('Home')),
                      DropdownMenuItem(value: '/shelf', child: Text('Shelf')),
                      DropdownMenuItem(value: '/browse', child: Text('Browse')),
                    ],
                    onChanged: (v) {
                      if (v != null) n.update((st) => st.copyWith(startTab: v));
                    },
                  ),
                ),
                ListTile(
                  title: const Text('Replay First-Run Onboarding'),
                  subtitle: const Text('Revisit theme canvas, trackers, and library setup'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.push('/onboarding'),
                ),
              ],
            ),
          if (section == 'shelf')
            KomaraGroupedSection(
              dividerIndent: 16,
              children: [
                SwitchListTile(
                  title: const Text('Skip Completed Series in Background Updates'),
                  value: s.skipCompletedUpdates,
                  onChanged: (v) => n.update((st) => st.copyWith(skipCompletedUpdates: v)),
                ),
                SwitchListTile(
                  title: const Text('Skip Unread-Capped Series'),
                  value: s.skipUnreadCappedUpdates,
                  onChanged: (v) => n.update((st) => st.copyWith(skipUnreadCappedUpdates: v)),
                ),
              ],
            ),
          if (section == 'browse')
            KomaraGroupedSection(
              dividerIndent: 16,
              children: [
                SwitchListTile(
                  title: const Text('Show Clips Sub-Tab in Browse'),
                  value: s.showClipsTab,
                  onChanged: (v) => n.update((st) => st.copyWith(showClipsTab: v)),
                ),
                SwitchListTile(
                  title: const Text('Show NSFW Extensions (when runtime opted in)'),
                  value: s.showNsfwExtensions,
                  onChanged: (v) => n.update((st) => st.copyWith(showNsfwExtensions: v)),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
