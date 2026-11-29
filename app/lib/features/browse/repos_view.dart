import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/models.dart';
import '../../core/extensions/bridge_adapter.dart';
import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';

/// Repos Manager sub-tab inside Browse (Section 4.2 D & 5.2).
/// Supports adding/toggling/removing user-supplied Mangayomi `index.json` and
/// Mihon/Aniyomi `index.min.json` repository URLs with trust confirmation.
class ReposView extends ConsumerStatefulWidget {
  const ReposView({super.key});

  @override
  ConsumerState<ReposView> createState() => _ReposViewState();
}

class _ReposViewState extends ConsumerState<ReposView> {
  bool _initializing = false;

  Future<void> _enableRuntime() async {
    setState(() => _initializing = true);
    final bridge = ref.read(extensionBridgeProvider);
    final ok = await bridge.enableAndInitializeRuntime();
    await ref.read(settingsProvider.notifier).update((s) => s.copyWith(extensionsOptedIn: true));
    if (!mounted) return;
    setState(() => _initializing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Extension runtime bridge initialized cleanly.'
              : 'Runtime opted in (bridge host ready for user repos).',
        ),
      ),
    );
  }

  Future<void> _showAddRepoDialog() async {
    final nameCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    String format = 'mangayomi';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Add Extension Repository'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Repository Name'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: urlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Repository URL (index.json / index.min.json)',
                    hintText: 'https://example.org/index.min.json',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: format,
                  decoration: const InputDecoration(labelText: 'Backend Format'),
                  items: const [
                    DropdownMenuItem(value: 'mangayomi', child: Text('Mangayomi (index.json)')),
                    DropdownMenuItem(value: 'mihon', child: Text('Mihon / Aniyomi (index.min.json)')),
                    DropdownMenuItem(value: 'kotatsu', child: Text('Kotatsu Parsers')),
                  ],
                  onChanged: (v) => setDialogState(() => format = v ?? 'mangayomi'),
                ),
                const SizedBox(height: 12),
                Text(
                  'Trust Confirmation: Third-party repositories are community-maintained and not affiliated with Komara.',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Trust & Add')),
          ],
        ),
      ),
    );

    if (confirmed != true) return;
    final url = urlCtrl.text.trim();
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please enter a valid https:// repository URL.')),
        );
      }
      return;
    }

    final repo = RepoStoreRecord(
      repoUrl: url,
      name: nameCtrl.text.trim().isEmpty ? uri.host : nameCtrl.text.trim(),
      format: format,
      enabled: true,
      trusted: true,
      lastRefreshedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await ref.read(databaseProvider).upsertRepoStore(repo);
    final bridge = ref.read(extensionBridgeProvider);
    if (bridge.isEnabled) {
      try {
        await bridge.addRepository(url, backend: format);
      } catch (_) {}
    }
    ref.read(libraryRefreshTickProvider.notifier).state++;
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final bridge = ref.watch(extensionBridgeProvider);
    final reposAsync = ref.watch(repoStoresProvider);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      bridge.isEnabled ? Icons.verified_rounded : Icons.extension_outlined,
                      color: bridge.isEnabled ? KomaraColors.successJade : KomaraColors.primaryVermilion,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        bridge.isEnabled
                            ? 'Extension Runtime Active'
                            : 'Enable Extension Support (Opt-In)',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  kAllowExtensionRuntime
                      ? 'Powered by AnymeXExtensionRuntimeBridge. Zero pre-installed repos — you control every repository URL.'
                      : 'Disabled at compile time in Play Store Clean flavor.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (kAllowExtensionRuntime && !bridge.isEnabled)
                      FilledButton.icon(
                        onPressed: _initializing ? null : _enableRuntime,
                        icon: _initializing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.power_settings_new_rounded, size: 18),
                        label: const Text('Enable Runtime'),
                      ),
                    if (bridge.isEnabled) ...[
                      FilledButton.icon(
                        onPressed: _showAddRepoDialog,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Add Repo URL'),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () async {
                          await bridge.disableRuntime();
                          await ref
                              .read(settingsProvider.notifier)
                              .update((s) => s.copyWith(extensionsOptedIn: false));
                          setState(() {});
                        },
                        child: const Text('Disable'),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Text('Your Repositories', style: Theme.of(context).textTheme.titleMedium),
            ),
            if (settings.extensionsOptedIn)
              TextButton.icon(
                onPressed: _showAddRepoDialog,
                icon: const Icon(Icons.add_link_rounded, size: 18),
                label: const Text('Add URL'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        reposAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Text('Error: $e'),
          data: (repos) {
            if (repos.isEmpty) {
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'No repositories added. Paste any Mangayomi index.json or Mihon/Aniyomi index.min.json URL after enabling runtime.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              );
            }
            return Column(
              children: repos.map((repo) {
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    title: Text(repo.name),
                    subtitle: Text('${repo.format.toUpperCase()} · ${repo.repoUrl}',
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline_rounded),
                      onPressed: () async {
                        await ref.read(databaseProvider).deleteRepoStore(repo.repoUrl);
                        ref.read(libraryRefreshTickProvider.notifier).state++;
                      },
                    ),
                  ),
                );
              }).toList(),
            );
          },
        ),
      ],
    );
  }
}
