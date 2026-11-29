import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/doh_resolver.dart';
import '../../core/state/komara_providers.dart';

/// Privacy & Security Sub-Screen (`/settings/privacy` — Section 4.2 F).
class PrivacySettingsScreen extends ConsumerWidget {
  const PrivacySettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);

    return Scaffold(
      appBar: AppBar(title: const Text('Privacy & Security')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('Incognito Mode'),
                  subtitle: const Text(
                    'Writes zero rows to History, pauses tracker sync, and suspends social & Gist writes.',
                  ),
                  value: settings.incognitoMode,
                  onChanged: (_) => notifier.toggleIncognito(),
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('Biometric / PIN App Lock'),
                  subtitle: const Text('Require device authentication to open Komara or hidden categories'),
                  value: settings.biometricLockApp,
                  onChanged: (v) async {
                    final ok = await ref
                        .read(platformBridgeProvider)
                        .authenticateBiometric(reason: 'Confirm biometric lock change');
                    if (ok) {
                      await notifier.update((s) => s.copyWith(biometricLockApp: v));
                    }
                  },
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('Block Screenshots & Recents Preview (FLAG_SECURE)'),
                  subtitle: const Text('Prevents OS screenshots and masks app preview in switcher'),
                  value: settings.flagSecure,
                  onChanged: (v) => notifier.setFlagSecure(v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Column(
              children: [
                ListTile(
                  title: const Text('DNS-over-HTTPS (DoH)'),
                  subtitle: Text(settings.dohProvider.label),
                  trailing: DropdownButton<DohProvider>(
                    value: settings.dohProvider,
                    items: DohProvider.values
                        .map((p) => DropdownMenuItem(value: p, child: Text(p.label)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        notifier.update((s) => s.copyWith(dohProvider: v));
                      }
                    },
                  ),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.cookie_outlined),
                  title: const Text('Clear Encrypted WebView Cookies'),
                  subtitle: const Text('Wipe all saved Legal Account sessions from Keystore/Keychain'),
                  onTap: () async {
                    await ref.read(secureCookieVaultProvider).clearAllWebCookies();
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Cleared all encrypted WebView sessions.')),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
