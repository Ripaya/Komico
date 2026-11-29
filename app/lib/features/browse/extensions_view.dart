import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/extensions/bridge_adapter.dart';
import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';

/// Extensions sub-tab inside Browse (Section 4.2 D & 5.2).
/// Strictly empty-state opt-in prompt until user enables the runtime in Repos.
class ExtensionsView extends ConsumerStatefulWidget {
  final VoidCallback onJumpToRepos;

  const ExtensionsView({super.key, required this.onJumpToRepos});

  @override
  ConsumerState<ExtensionsView> createState() => _ExtensionsViewState();
}

class _ExtensionsViewState extends ConsumerState<ExtensionsView> {
  String _selectedBackend = 'all';
  String _langFilter = 'all';

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final bridge = ref.watch(extensionBridgeProvider);

    if (!kAllowExtensionRuntime) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'This Play Store Clean flavor (ripe.komara.clean) omits third-party extension runtimes. Use Local Vault or Official Legal Accounts.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    if (!settings.extensionsOptedIn || !bridge.isEnabled) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.extension_off_outlined, size: 44, color: KomaraColors.secondarySlate),
                  const SizedBox(height: 12),
                  Text('Opt-In Extension Runtime Disabled',
                      style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  Text(
                    'Komara ships with zero pre-installed extension repositories. Enable the AnymeX Extension Runtime Bridge and add your own Mangayomi or Mihon/Aniyomi repo URLs in Repos.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: widget.onJumpToRepos,
                    icon: const Icon(Icons.settings_input_component_rounded, size: 18),
                    label: const Text('Configure in Repos'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final installed = bridge.getInstalledMangaSources();
    final available = bridge.getAvailableMangaExtensions().where((e) {
      if (!settings.showNsfwExtensions && (e.isNsfw ?? false)) return false;
      if (_selectedBackend != 'all' &&
          (e.managerId ?? 'mangayomi').toLowerCase() != _selectedBackend) {
        return false;
      }
      if (_langFilter != 'all' && (e.lang ?? '').toLowerCase() != _langFilter) return false;
      return true;
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final b in const [
                ('all', 'All Backends'),
                ('mangayomi', 'Mangayomi'),
                ('aniyomi', 'Aniyomi/Mihon'),
                ('kotatsu', 'Kotatsu'),
                ('sora', 'Sora'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(b.$2),
                    selected: _selectedBackend == b.$1,
                    onSelected: (_) => setState(() => _selectedBackend = b.$1),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            ChoiceChip(
              label: const Text('All Langs'),
              selected: _langFilter == 'all',
              onSelected: (_) => setState(() => _langFilter = 'all'),
            ),
            const SizedBox(width: 8),
            ChoiceChip(
              label: const Text('EN'),
              selected: _langFilter == 'en',
              onSelected: (_) => setState(() => _langFilter = 'en'),
            ),
            const Spacer(),
            TextButton.icon(
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Refresh'),
              onPressed: () async {
                await bridge.refreshAll();
                if (mounted) setState(() {});
              },
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text('Installed (${installed.length})', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 6),
        if (installed.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('No extensions installed yet.'),
          )
        else
          ...installed.map(
            (s) => Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text(s.name),
                subtitle: Text('${s.origin.badgeLabel} · ${s.lang.toUpperCase()}'),
                trailing: const Icon(Icons.check_circle_outline_rounded,
                    color: KomaraColors.successJade),
              ),
            ),
          ),
        const SizedBox(height: 16),
        Text('Available (${available.length})', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 6),
        if (available.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('Add a repository URL in Browse -> Repos to list available extensions.'),
          )
        else
          ...available.map(
            (ext) => Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text(ext.name ?? 'Unnamed'),
                subtitle: Text('${ext.managerId ?? 'mangayomi'} · v${ext.version ?? '1.0'} · ${(ext.lang ?? 'en').toUpperCase()}'),
                trailing: FilledButton.tonal(
                  onPressed: () async {
                    await bridge.installExtension(ext);
                    if (mounted) setState(() {});
                  },
                  child: const Text('Install'),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
