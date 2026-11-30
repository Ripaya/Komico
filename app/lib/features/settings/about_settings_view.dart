import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart';
import '../../core/theme/color_tokens.dart';
import '../shared/komara_components.dart';

class AboutSettingsView extends StatelessWidget {
  const AboutSettingsView({super.key});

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
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.7),
              ),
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
                        Text(
                          kAppName,
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        Text(
                          'v$kAppVersion · ${kReleaseChannel.displayName} · $kFlavorLabel',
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
                        applicationName: kAppName,
                        applicationVersion:
                            '$kAppVersion (${kReleaseChannel.displayName})',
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
