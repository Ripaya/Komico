import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../../app/theme/komico_theme.dart';
import '../fetcher/fetcher_providers.dart';
import '../manager/manager_providers.dart';
import '../manager/models.dart';

/// Tab 4: Settings (Internal: Controller — Section 10).
/// Never exposes internal module names (`Controller`, `Fetcher`, `Manager`) in release UI.
/// Build-Flavor Gating:
/// - `BuildFlavor.release`: shows standard everyday sections only.
/// - `BuildFlavor.beta` / `BuildFlavor.debug`: unlocks Developer & Diagnostics section.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({
    super.key,
    required this.onOpenRepositories,
  });

  final VoidCallback onOpenRepositories;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  static const _accentChoices = [
    0xFF3869F4, // Royal Blue (Default)
    0xFF7E49B3, // Ambient Purple
    0xFF2EA885, // Emerald
    0xFFE2725B, // Terracotta
    0xFFDA9B2A, // Amber
  ];

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  void _showHowKomicoWorksGuide() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('How Komico Works', style: Theme.of(ctx).textTheme.headlineMedium),
              const SizedBox(height: 12),
              Text(
                '• Personal Cloud Sync: Sign in with Google Drive or GitHub Secret Gists to keep your library, history, and preferences synced without a central user database.\n\n'
                '• Extensions & Archives: Add your preferred Mihon or Mangayomi repositories under Browse, or read local .cbz, .cbr, and .epub files offline.\n\n'
                '• Spacious Reader: Switch between Vertical Scroll, Right-to-Left, Left-to-Right, and Double-Page Spread with real-time GPU upscaling and warm night filtering.',
                style: Theme.of(ctx).textTheme.bodyLarge,
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Close'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openContentPreferencesSheet() async {
    final current = ref.read(komicoManagerProvider).preferences;
    final draft = Map<ContentFormat, FormatPreference>.from(current.formats);

    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Content Preferences', style: Theme.of(ctx).textTheme.headlineMedium),
              const SizedBox(height: 14),
              ...ContentFormat.values.map((fmt) {
                final pref = draft[fmt] ?? FormatPreference.neutral;
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(fmt.displayName),
                  trailing: ChoiceChip(
                    label: Text(pref.name.toUpperCase()),
                    selected: pref == FormatPreference.like,
                    onSelected: (_) => setSheetState(() => draft[fmt] = pref.next()),
                  ),
                  onTap: () => setSheetState(() => draft[fmt] = pref.next()),
                );
              }),
              const SizedBox(height: 14),
              ElevatedButton(
                onPressed: () async {
                  await ref
                      .read(komicoManagerProvider.notifier)
                      .updatePreferences(current.copyWith(formats: draft));
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                child: const Text('Save Preferences'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(komicoManagerProvider);
    final buildConfig = ref.watch(buildConfigProvider);
    final prefs = appState.preferences;
    final uiScale = prefs.uiScale;
    final spacing = KomicoSpacing(uiScale);
    final accent = Color(prefs.accentColorValue);

    final providerLabel = switch (appState.authProvider) {
      AuthProviderType.google => 'Google Drive (Komico folder)',
      AuthProviderType.github => 'GitHub Secret Gist (komico_vault)',
      AuthProviderType.guest => 'Guest (Local Device Only)',
      AuthProviderType.none => 'Not Signed In',
    };

    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: [
          SliverAppBar(
            floating: true,
            snap: true,
            backgroundColor: Colors.transparent,
            elevation: 0,
            toolbarHeight: 64,
            titleSpacing: spacing.horizontalPadding,
            title: Text('Settings', style: Theme.of(context).textTheme.headlineMedium),
          ),

          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              spacing.horizontalPadding,
              8,
              spacing.horizontalPadding,
              116,
            ),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                // 1. Account & Sync
                _SectionHeader(title: 'Account & Sync', accent: accent),
                GlassPanel(
                  blurSigma: prefs.glassBlurSigma,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.cloud_done_rounded, color: accent),
                        title: Text(appState.profile?.nickname ?? 'Komico Reader'),
                        subtitle: Text(
                          appState.profile?.username.isNotEmpty == true
                              ? '@${appState.profile!.username} • $providerLabel'
                              : providerLabel,
                        ),
                      ),
                      if (appState.syncError != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Text(
                            appState.syncError!,
                            style: const TextStyle(color: Color(0xFFFFB4AB), fontSize: 13),
                          ),
                        ),
                      Row(
                        children: [
                          if (appState.authProvider == AuthProviderType.guest)
                            Expanded(
                              child: ElevatedButton(
                                onPressed: () => ref.read(komicoManagerProvider.notifier).signOut(),
                                child: const Text('Link Account'),
                              ),
                            )
                          else
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: appState.isSyncing
                                    ? null
                                    : () => ref.read(komicoManagerProvider.notifier).syncNow(),
                                icon: const Icon(Icons.sync_rounded),
                                label: Text(appState.isSyncing ? 'Syncing…' : 'Sync Now'),
                              ),
                            ),
                          const SizedBox(width: 10),
                          OutlinedButton(
                            onPressed: () async {
                              final username = appState.profile?.username ?? 'reader';
                              try {
                                final service = ref.read(passkeyRegistryProvider);
                                var password = await service.getLocalAccessPassword(username);
                                if (password == null || password.isEmpty) {
                                  final created = await service.createAndRegisterPasskey(
                                    username: username,
                                    nickname: appState.profile?.nickname ?? username,
                                  );
                                  password = created.accessPassword;
                                  if (appState.profile != null) {
                                    await ref.read(komicoManagerProvider.notifier).saveProfile(
                                          appState.profile!.copyWith(
                                            passkeyCredentialId: created.credentialId,
                                          ),
                                        );
                                  }
                                }
                                if (!context.mounted) return;
                                await showDialog<void>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: const Text('Encrypted Access Password'),
                                    content: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          'Stored locally with Android Keystore encryption. Never uploaded to any server.',
                                        ),
                                        const SizedBox(height: 12),
                                        SelectableText(
                                          password ?? 'Unavailable',
                                          style: const TextStyle(
                                            fontFamily: 'monospace',
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                    actions: [
                                      if (password != null)
                                        TextButton(
                                          onPressed: () {
                                            Clipboard.setData(ClipboardData(text: password!));
                                            _showSnack('Access password copied.');
                                          },
                                          child: const Text('Copy'),
                                        ),
                                      ElevatedButton(
                                        onPressed: () => Navigator.of(ctx).pop(),
                                        child: const Text('Close'),
                                      ),
                                    ],
                                  ),
                                );
                              } catch (e) {
                                _showSnack('Access password error: $e');
                              }
                            },
                            child: const Text('Access Key'),
                          ),
                        ],
                      ),
                      if (appState.authProvider == AuthProviderType.google ||
                          appState.authProvider == AuthProviderType.github) ...[
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: () async {
                            final confirmed = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: const Text('Sign Out?'),
                                content: const Text(
                                  'Your cloud vault remains safe in your account. You can sign back in anytime.',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.of(ctx).pop(false),
                                    child: const Text('Cancel'),
                                  ),
                                  ElevatedButton(
                                    onPressed: () => Navigator.of(ctx).pop(true),
                                    child: const Text('Sign Out'),
                                  ),
                                ],
                              ),
                            );
                            if (confirmed == true) {
                              await ref.read(komicoManagerProvider.notifier).signOut();
                            }
                          },
                          icon: const Icon(Icons.logout_rounded),
                          label: const Text('Sign Out'),
                        ),
                      ],
                    ],
                  ),
                ),

                SizedBox(height: spacing.sectionGap),

                // 2. Appearance
                _SectionHeader(title: 'Appearance', accent: accent),
                GlassPanel(
                  blurSigma: prefs.glassBlurSigma,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'UI Scale (${prefs.uiScale.toStringAsFixed(2)}x)',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Slider(
                        value: prefs.uiScale,
                        min: 0.85,
                        max: 1.35,
                        divisions: 10,
                        activeColor: accent,
                        onChanged: (v) => ref
                            .read(komicoManagerProvider.notifier)
                            .updatePreferences(prefs.copyWith(uiScale: v)),
                      ),
                      const SizedBox(height: 8),
                      Text('Accent Color', style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: _accentChoices.map((colorVal) {
                          final selected = prefs.accentColorValue == colorVal;
                          return InkWell(
                            borderRadius: BorderRadius.circular(24),
                            onTap: () => ref
                                .read(komicoManagerProvider.notifier)
                                .updatePreferences(prefs.copyWith(accentColorValue: colorVal)),
                            child: Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: Color(colorVal),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: selected ? Colors.white : Colors.transparent,
                                  width: 3,
                                ),
                              ),
                              child: selected ? const Icon(Icons.check_rounded, size: 22) : null,
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Glass Blur Intensity (${prefs.glassBlurSigma.round()})',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Slider(
                        value: prefs.glassBlurSigma,
                        min: 4,
                        max: 28,
                        activeColor: accent,
                        onChanged: (v) => ref
                            .read(komicoManagerProvider.notifier)
                            .updatePreferences(prefs.copyWith(glassBlurSigma: v)),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Show Continue Reading on Home'),
                        value: prefs.showContinueReading,
                        activeColor: accent,
                        onChanged: (v) => ref
                            .read(komicoManagerProvider.notifier)
                            .updatePreferences(prefs.copyWith(showContinueReading: v)),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Show Library on Home'),
                        value: prefs.showLibraryOnHome,
                        activeColor: accent,
                        onChanged: (v) => ref
                            .read(komicoManagerProvider.notifier)
                            .updatePreferences(prefs.copyWith(showLibraryOnHome: v)),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Show Recommendations on Home'),
                        value: prefs.showRecommendations,
                        activeColor: accent,
                        onChanged: (v) => ref
                            .read(komicoManagerProvider.notifier)
                            .updatePreferences(prefs.copyWith(showRecommendations: v)),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Show Popular Grid on Home'),
                        value: prefs.showPopular,
                        activeColor: accent,
                        onChanged: (v) => ref
                            .read(komicoManagerProvider.notifier)
                            .updatePreferences(prefs.copyWith(showPopular: v)),
                      ),
                    ],
                  ),
                ),

                SizedBox(height: spacing.sectionGap),

                // 3. Reader
                _SectionHeader(title: 'Reader', accent: accent),
                GlassPanel(
                  blurSigma: prefs.glassBlurSigma,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Default Layout', style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: ReadingLayout.values.map((l) {
                          return ChoiceChip(
                            label: Text(l.label),
                            selected: prefs.readerDefaults.layout == l,
                            onSelected: (_) => ref.read(komicoManagerProvider.notifier).updatePreferences(
                                  prefs.copyWith(
                                    readerDefaults: prefs.readerDefaults.copyWith(layout: l),
                                  ),
                                ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 16),
                      Text('Upscaler Quality', style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: UpscalerQuality.values.map((q) {
                          return ChoiceChip(
                            label: Text(q.label),
                            selected: prefs.readerDefaults.upscaler == q,
                            onSelected: (_) => ref.read(komicoManagerProvider.notifier).updatePreferences(
                                  prefs.copyWith(
                                    readerDefaults: prefs.readerDefaults.copyWith(upscaler: q),
                                  ),
                                ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 16),
                      Text('Tap Zones', style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: TapZonePreset.values.map((tz) {
                          return ChoiceChip(
                            label: Text(tz.label),
                            selected: prefs.readerDefaults.tapZones == tz,
                            onSelected: (_) => ref.read(komicoManagerProvider.notifier).updatePreferences(
                                  prefs.copyWith(
                                    readerDefaults: prefs.readerDefaults.copyWith(tapZones: tz),
                                  ),
                                ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Preload Chapters (${prefs.readerDefaults.preloadChapters})',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Slider(
                        value: prefs.readerDefaults.preloadChapters.toDouble(),
                        min: 1,
                        max: 5,
                        divisions: 4,
                        activeColor: accent,
                        onChanged: (v) => ref.read(komicoManagerProvider.notifier).updatePreferences(
                              prefs.copyWith(
                                readerDefaults: prefs.readerDefaults.copyWith(preloadChapters: v.round()),
                              ),
                            ),
                      ),
                    ],
                  ),
                ),

                SizedBox(height: spacing.sectionGap),

                // 4. Extensions & Preferences
                _SectionHeader(title: 'Extensions & Preferences', accent: accent),
                GlassPanel(
                  blurSigma: prefs.glassBlurSigma,
                  child: Column(
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.extension_rounded),
                        title: const Text('Manage Repositories'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: widget.onOpenRepositories,
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.tune_rounded),
                        title: const Text('Content Preferences (Like / Neutral / Dislike)'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: _openContentPreferencesSheet,
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.cookie_outlined),
                        title: const Text('Clear WebView & Cloudflare Cookies'),
                        onTap: () async {
                          try {
                            await CookieManager.instance().deleteAllCookies();
                            await ref.read(mihonBridgeProvider).clearCookies();
                            _showSnack('Cleared WebView and extension cookies.');
                          } catch (e) {
                            _showSnack('Could not clear cookies: $e');
                          }
                        },
                      ),
                    ],
                  ),
                ),

                SizedBox(height: spacing.sectionGap),

                // 5. Storage & Data
                _SectionHeader(title: 'Storage & Data', accent: accent),
                GlassPanel(
                  blurSigma: prefs.glassBlurSigma,
                  child: Column(
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Wi-Fi Only Downloads'),
                        value: prefs.wifiOnlyDownloads,
                        activeColor: accent,
                        onChanged: (v) => ref
                            .read(komicoManagerProvider.notifier)
                            .updatePreferences(prefs.copyWith(wifiOnlyDownloads: v)),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Auto-Delete Read Chapters'),
                        value: prefs.autoDeleteReadChapters,
                        activeColor: accent,
                        onChanged: (v) => ref
                            .read(komicoManagerProvider.notifier)
                            .updatePreferences(prefs.copyWith(autoDeleteReadChapters: v)),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Opt-In Crash Diagnostics'),
                        subtitle: const Text('Send anonymous crash reports to help fix bugs'),
                        value: prefs.crashDiagnosticsEnabled,
                        activeColor: accent,
                        onChanged: (v) => ref
                            .read(komicoManagerProvider.notifier)
                            .updatePreferences(prefs.copyWith(crashDiagnosticsEnabled: v)),
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.cleaning_services_rounded),
                        title: const Text('Clear Cached Pages'),
                        onTap: () async {
                          try {
                            final cleared = await ref.read(komicoManagerProvider.notifier).clearImageCache();
                            _showSnack('Cleared ${(cleared / (1024 * 1024)).toStringAsFixed(1)} MB.');
                          } catch (e) {
                            _showSnack('Failed to clear page cache: $e');
                          }
                        },
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.upload_file_rounded),
                        title: const Text('Export .komico Local Backup'),
                        onTap: () async {
                          try {
                            final file = await ref.read(komicoManagerProvider.notifier).exportLocalBackup();
                            _showSnack('Exported backup to ${file.path}');
                          } catch (e) {
                            _showSnack('Backup export failed: $e');
                          }
                        },
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.file_open_rounded),
                        title: const Text('Import .komico Local Backup'),
                        onTap: () async {
                          try {
                            final picked = await FilePicker.platform.pickFiles(type: FileType.any);
                            final path = picked?.files.single.path;
                            if (path == null) return;
                            await ref.read(komicoManagerProvider.notifier).importLocalBackup(File(path));
                            _showSnack('Backup restored successfully.');
                          } catch (e) {
                            _showSnack('Backup import failed: $e');
                          }
                        },
                      ),
                    ],
                  ),
                ),

                SizedBox(height: spacing.sectionGap),

                // 6. About & Help (ONLY place outside Onboarding where "How Komico Works" appears)
                _SectionHeader(title: 'About & Help', accent: accent),
                GlassPanel(
                  blurSigma: prefs.glassBlurSigma,
                  child: Column(
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.info_outline_rounded),
                        title: const Text('Komico'),
                        subtitle: Text(
                          'Version ${buildConfig.versionName} (${buildConfig.channel.name.toUpperCase()} • build ${buildConfig.versionCode})',
                        ),
                        trailing: TextButton(
                          onPressed: () async {
                            final update = await ref.read(passkeyRegistryProvider).checkForUpdates();
                            if (update == null) {
                              _showSnack('Could not reach update service.');
                            } else if (update.updateAvailable) {
                              _showSnack('Update available: v${update.latestVersion}');
                            } else {
                              _showSnack('You are up to date (v${buildConfig.versionName}).');
                            }
                          },
                          child: const Text('Check Updates'),
                        ),
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.description_outlined),
                        title: const Text('Open-Source Licenses'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => showLicensePage(
                          context: context,
                          applicationName: 'Komico',
                          applicationVersion: buildConfig.versionName,
                        ),
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.help_outline_rounded),
                        title: const Text('How Komico Works'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: _showHowKomicoWorksGuide,
                      ),
                    ],
                  ),
                ),

                // 7. Build-Flavor Gated Developer & Diagnostics Section (Beta / Debug ONLY)
                if (buildConfig.isDeveloperEnabled) ...[
                  SizedBox(height: spacing.sectionGap),
                  const _SectionHeader(title: 'Developer & Diagnostics', accent: Colors.amberAccent),
                  GlassPanel(
                    blurSigma: prefs.glassBlurSigma,
                    borderColor: Colors.amberAccent.withValues(alpha: 0.35),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Flavor: ${buildConfig.flavor.name} • Channel: ${buildConfig.channel.name}',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            OutlinedButton(
                              onPressed: () async {
                                final diag = await ref.read(mihonBridgeProvider).getBridgeDiagnostics();
                                _showSnack('Bridge: $diag');
                              },
                              child: const Text('Inspect Mihon Bridge'),
                            ),
                            OutlinedButton(
                              onPressed: () async {
                                if (!prefs.crashDiagnosticsEnabled) {
                                  _showSnack('Enable Crash Diagnostics first to send a test event.');
                                  return;
                                }
                                await Sentry.captureMessage('Komico diagnostic test event');
                                _showSnack('Sent diagnostic test event.');
                              },
                              child: const Text('Sentry Test Trigger'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Shader Params: strength=${prefs.readerDefaults.upscaler.shaderStrength.toStringAsFixed(2)}, warmth=${prefs.readerDefaults.warmNightFilter.toStringAsFixed(2)}',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 10),
                        Container(
                          height: 150,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: ListView.builder(
                            itemCount: appState.diagnosticLogs.length,
                            itemBuilder: (_, i) => Text(
                              appState.diagnosticLogs[i],
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11.5,
                                color: KomicoPalette.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.accent});

  final String title;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, left: 4),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: accent,
              letterSpacing: 0.2,
            ),
      ),
    );
  }
}
