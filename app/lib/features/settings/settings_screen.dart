import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/database/models.dart';
import '../../core/extensions/bridge_adapter.dart';
import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';
import '../shared/komara_cover.dart';
import 'data_sync_matrix_screen.dart';
import 'privacy_screen.dart';

/// Tab 4: Settings Hub (`/settings` — Section 4.2 F).
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);

    final sections = [
      ('general', 'General', 'Start tab (${settings.startTab}), language, confirm exit', Icons.tune_rounded),
      ('appearance', 'Appearance', '${settings.themeMode.name} · Dynamic Color ${settings.dynamicColor ? 'On' : 'Off'}', Icons.palette_outlined),
      ('shelf', 'Shelf & Library', 'Updates ${settings.backgroundUpdateFreq} · Smart skip rules', Icons.collections_bookmark_outlined),
      ('reader', 'Reader', '${settings.defaultReaderMode.label} · ${settings.tapZonePreset.label} tap zones', Icons.chrome_reader_mode_outlined),
      ('browse', 'Browse & Extensions', settings.extensionsOptedIn ? 'Opt-in runtime enabled' : 'Clean default (disabled)', Icons.extension_outlined),
      ('downloads', 'Downloads', '${settings.concurrentPages} pages · Download Ahead ${settings.downloadAheadCount}', Icons.download_outlined),
      ('privacy', 'Privacy & Security', '${settings.incognitoMode ? 'Incognito On · ' : ''}DoH ${settings.dohProvider.label}', Icons.shield_outlined),
      ('data_sync', 'Data & Sync', 'Trackers, Policy Matrix, .tachibk & ZIP backups', Icons.sync_alt_rounded),
      ('social', 'Social Controls', settings.hideAllSocialUi ? 'All social UI hidden' : (settings.sovereignHandle != null ? '@${settings.sovereignHandle}' : 'Guest read-only'), Icons.forum_outlined),
      ('about', 'About Komara', 'v1.0.0 · Legal safe harbor & open-source licenses', Icons.info_outline_rounded),
    ];

    return Scaffold(
      appBar: buildKomaraAppBar(
        context: context,
        incognito: settings.incognitoMode,
        title: const Text('Settings'),
      ),
      body: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: sections.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, idx) {
          final s = sections[idx];
          return Card(
            child: ListTile(
              leading: Icon(s.$4, color: KomaraColors.primaryVermilion),
              title: Text(s.$2),
              subtitle: Text(s.$3, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => context.push('/settings/${s.$1}'),
            ),
          );
        },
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
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('Android 12+ Dynamic Color'),
                  value: s.dynamicColor,
                  onChanged: (v) => n.update((st) => st.copyWith(dynamicColor: v)),
                ),
                const Divider(),
                ListTile(
                  title: const Text('Theme Surface'),
                  trailing: DropdownButton<KomaraThemeMode>(
                    value: s.themeMode,
                    items: const [
                      DropdownMenuItem(value: KomaraThemeMode.obsidianDark, child: Text('Obsidian Dark')),
                      DropdownMenuItem(value: KomaraThemeMode.amoledBlack, child: Text('AMOLED Black')),
                      DropdownMenuItem(value: KomaraThemeMode.warmPaperLight, child: Text('Warm Paper Light')),
                      DropdownMenuItem(value: KomaraThemeMode.system, child: Text('System')),
                    ],
                    onChanged: (v) {
                      if (v != null) n.update((st) => st.copyWith(themeMode: v));
                    },
                  ),
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('Cover-Derived Tonal Accent'),
                  subtitle: const Text('Tint Series Detail headers while clamping WCAG AA >= 4.5:1'),
                  value: s.coverDerivedAccent,
                  onChanged: (v) => n.update((st) => st.copyWith(coverDerivedAccent: v)),
                ),
                const Divider(),
                ListTile(
                  title: const Text('Motion Speed'),
                  trailing: DropdownButton<MotionSpeed>(
                    value: s.motionSpeed,
                    items: const [
                      DropdownMenuItem(value: MotionSpeed.normal, child: Text('Normal')),
                      DropdownMenuItem(value: MotionSpeed.fast, child: Text('Fast')),
                      DropdownMenuItem(value: MotionSpeed.reduced, child: Text('Reduced')),
                    ],
                    onChanged: (v) {
                      if (v != null) n.update((st) => st.copyWith(motionSpeed: v));
                    },
                  ),
                ),
              ],
            ),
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
      appBar: AppBar(title: const Text('Reader Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('Smart Auto-Detection (Webtoon vs. Manga)'),
                  subtitle: const Text('Inspects aspect ratio (>2.2) & medium metadata automatically'),
                  value: s.smartReaderAutoDetect,
                  onChanged: (v) => n.update((st) => st.copyWith(smartReaderAutoDetect: v)),
                ),
                const Divider(),
                ListTile(
                  title: const Text('Default Reading Mode'),
                  trailing: DropdownButton<ReaderMode>(
                    value: s.defaultReaderMode,
                    items: ReaderMode.values
                        .map((m) => DropdownMenuItem(value: m, child: Text(m.label)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) n.update((st) => st.copyWith(defaultReaderMode: v));
                    },
                  ),
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('Webtoon Auto-Crop Borders'),
                  value: s.webtoonAutoCrop,
                  onChanged: (v) => n.update((st) => st.copyWith(webtoonAutoCrop: v)),
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('Hardware Volume-Key Page Turns'),
                  value: s.volumeKeyTurns,
                  onChanged: (v) => n.update((st) => st.copyWith(volumeKeyTurns: v)),
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('Keep Screen On While Reading'),
                  value: s.keepScreenOn,
                  onChanged: (v) => n.update((st) => st.copyWith(keepScreenOn: v)),
                ),
              ],
            ),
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
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.queue_rounded, color: KomaraColors.primaryVermilion),
                  title: const Text('Open Download Queue'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.push('/downloads'),
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('Wi-Fi Only Downloads'),
                  value: s.wifiOnlyDownloads,
                  onChanged: (v) => n.update((st) => st.copyWith(wifiOnlyDownloads: v)),
                ),
                const Divider(),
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
                const Divider(),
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
                const Divider(),
                SwitchListTile(
                  title: const Text('Save Chapters as .cbz Archives'),
                  subtitle: const Text('Disable to store raw image folders'),
                  value: s.downloadAsCbz,
                  onChanged: (v) => n.update((st) => st.copyWith(downloadAsCbz: v)),
                ),
              ],
            ),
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
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('Hide All Social UI Completely'),
                  subtitle: const Text('Removes comments, stacks, clips, and clubs across the app'),
                  value: s.hideAllSocialUi,
                  onChanged: (v) => n.update((st) => st.copyWith(hideAllSocialUi: v)),
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('Blur Spoiler Comments by Default'),
                  value: s.defaultBlurSpoilers,
                  onChanged: (v) => n.update((st) => st.copyWith(defaultBlurSpoilers: v)),
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('Show Following Activity on Home'),
                  value: s.showFollowingStripOnHome,
                  onChanged: (v) => n.update((st) => st.copyWith(showFollowingStripOnHome: v)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(Icons.key_rounded, color: KomaraColors.tertiaryAmber),
              title: Text(
                s.sovereignHandle != null
                    ? 'Sovereign Identity: @${s.sovereignHandle}'
                    : 'Create Sovereign @handle (Ed25519 + GitHub Gist)',
              ),
              subtitle: const Text(
                'Private Ed25519 key stays in Keystore/Keychain; AES-256-GCM recovery stored in your own GitHub Gist.',
              ),
              trailing: FilledButton.tonal(
                onPressed: () async {
                  final kp = await ref.read(ed25519SignerProvider).generateAndStoreKeyPair();
                  final handleCtrl = TextEditingController(text: s.sovereignHandle ?? 'komara_reader');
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
                        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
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
    return Scaffold(
      appBar: AppBar(title: const Text('About Komara')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Komara (ripe.komara)', style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 4),
                  Text(
                    'Version 1.0.0 · ${kAllowExtensionRuntime ? 'GitHub / Obtainium Flavor' : 'Play Store Clean Flavor'}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Legal Safe Harbor: Komara is an open-source sequential art reader, metadata organizer, and community tracker. It never hosts, bundles, or redistributes copyrighted chapters or third-party extensions, and ships with zero pre-installed extension repositories.',
                  ),
                  const SizedBox(height: 14),
                  OutlinedButton(
                    onPressed: () => showLicensePage(
                      context: context,
                      applicationName: 'Komara',
                      applicationVersion: '1.0.0',
                    ),
                    child: const Text('Open-Source Licenses'),
                  ),
                ],
              ),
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

    return Scaffold(
      appBar: AppBar(title: Text(section.toUpperCase())),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (section == 'general')
            Card(
              child: ListTile(
                title: const Text('Start Tab'),
                trailing: DropdownButton<String>(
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
            ),
          if (section == 'shelf')
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    title: const Text('Skip Completed Series in Background Updates'),
                    value: s.skipCompletedUpdates,
                    onChanged: (v) => n.update((st) => st.copyWith(skipCompletedUpdates: v)),
                  ),
                  const Divider(),
                  SwitchListTile(
                    title: const Text('Skip Unread-Capped Series'),
                    value: s.skipUnreadCappedUpdates,
                    onChanged: (v) => n.update((st) => st.copyWith(skipUnreadCappedUpdates: v)),
                  ),
                ],
              ),
            ),
          if (section == 'browse')
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    title: const Text('Show Clips Sub-Tab in Browse'),
                    value: s.showClipsTab,
                    onChanged: (v) => n.update((st) => st.copyWith(showClipsTab: v)),
                  ),
                  const Divider(),
                  SwitchListTile(
                    title: const Text('Show NSFW Extensions (when runtime opted in)'),
                    value: s.showNsfwExtensions,
                    onChanged: (v) => n.update((st) => st.copyWith(showNsfwExtensions: v)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
