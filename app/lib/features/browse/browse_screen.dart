import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/database/models.dart';
import '../../core/legal_sources/authenticated_web_source.dart';
import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';
import '../shared/komara_cover.dart';
import 'clips_view.dart';
import 'extensions_view.dart';
import 'repos_view.dart';

enum _BrowseSubTab { sources, extensions, repos, clips }

/// Tab 3: Browse (`/browse` — Section 4.2 D).
/// Clean single segmented header: Sources | Extensions | Repos | Clips (optional).
class BrowseScreen extends ConsumerStatefulWidget {
  const BrowseScreen({super.key});

  @override
  ConsumerState<BrowseScreen> createState() => _BrowseScreenState();
}

class _BrowseScreenState extends ConsumerState<BrowseScreen> {
  _BrowseSubTab _tab = _BrowseSubTab.sources;

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final showClips = settings.showClipsTab && !settings.hideAllSocialUi;
    if (!showClips && _tab == _BrowseSubTab.clips) {
      _tab = _BrowseSubTab.sources;
    }

    return Scaffold(
      appBar: buildKomaraAppBar(
        context: context,
        incognito: settings.incognitoMode,
        title: const Text('Browse'),
        actions: [
          if (!settings.hideAllSocialUi)
            IconButton(
              tooltip: 'Recommendation Stacks',
              icon: const Icon(Icons.layers_outlined),
              onPressed: () => context.push('/stacks'),
            ),
          if (!settings.hideAllSocialUi)
            IconButton(
              tooltip: 'Buddy-Read Clubs',
              icon: const Icon(Icons.groups_outlined),
              onPressed: () => context.push('/clubs'),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<_BrowseSubTab>(
                showSelectedIcon: false,
                segments: [
                  const ButtonSegment(value: _BrowseSubTab.sources, label: Text('Sources')),
                  const ButtonSegment(value: _BrowseSubTab.extensions, label: Text('Extensions')),
                  const ButtonSegment(value: _BrowseSubTab.repos, label: Text('Repos')),
                  if (showClips)
                    const ButtonSegment(value: _BrowseSubTab.clips, label: Text('Clips')),
                ],
                selected: {_tab},
                onSelectionChanged: (s) => setState(() => _tab = s.first),
              ),
            ),
          ),
          Expanded(
            child: switch (_tab) {
              _BrowseSubTab.sources => const _SourcesSubView(),
              _BrowseSubTab.extensions => ExtensionsView(
                  onJumpToRepos: () => setState(() => _tab = _BrowseSubTab.repos),
                ),
              _BrowseSubTab.repos => const ReposView(),
              _BrowseSubTab.clips => const ClipsView(),
            },
          ),
        ],
      ),
    );
  }
}

class _SourcesSubView extends ConsumerStatefulWidget {
  const _SourcesSubView();

  @override
  ConsumerState<_SourcesSubView> createState() => _SourcesSubViewState();
}

class _SourcesSubViewState extends ConsumerState<_SourcesSubView> {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _searchingCatalog = false;
  List<WorkRecord> _catalogResults = const [];

  Future<void> _pickLocalVaultFolder() async {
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
      final units = await local.getUnitList(item.url);
      await db.upsertUnits(
        units
            .map(
              (u) => UnitRecord(
                unitId: '$workKey:${u.url.hashCode}',
                workKey: workKey,
                unitNum: u.unitNum,
                title: u.title,
                scanlator: u.scanlator,
                url: u.url,
                uploadedAt: u.uploadedAt,
                isDownloaded: true,
                localPath: u.url,
              ),
            )
            .toList(),
      );
    }
    ref.read(libraryRefreshTickProvider.notifier).state++;
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Indexed ${page.items.length} local vault works (.nomedia verified).')),
    );
  }

  Future<void> _searchAniListCatalog() async {
    final q = _searchCtrl.text.trim();
    if (q.isEmpty) return;
    setState(() => _searchingCatalog = true);
    try {
      final results = await ref.read(anilistClientProvider).searchTitles(q);
      if (mounted) {
        setState(() {
          _catalogResults = results;
          _searchingCatalog = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _searchingCatalog = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Offline or rate-limited; showing local results only.')),
        );
      }
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bridge = ref.watch(extensionBridgeProvider);
    final bridgedSources = bridge.getInstalledMangaSources();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        // Global search across catalog & enabled sources
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search_rounded),
                  hintText: 'Search AniList / sources...',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => _searchAniListCatalog(),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _searchingCatalog ? null : _searchAniListCatalog,
              child: _searchingCatalog
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('Search'),
            ),
          ],
        ),
        if (_catalogResults.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Catalog Matches', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          ..._catalogResults.map(
            (w) => Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text(w.title),
                subtitle: Text('${w.medium.label} · ${w.status}'),
                trailing: FilledButton.tonal(
                  onPressed: () async {
                    await ref.read(databaseProvider).upsertWork(w.copyWith(inShelf: true));
                    ref.read(libraryRefreshTickProvider.notifier).state++;
                    if (!context.mounted) return;
                    context.push('/work/${Uri.encodeComponent(w.workKey)}');
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ],

        const SizedBox(height: 20),
        Text('Local Vault (BYOC)', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Card(
          child: ListTile(
            leading: const Icon(Icons.folder_zip_rounded, color: KomaraColors.primaryVermilion),
            title: const Text('Local CBZ / CBR / ZIP / EPUB / PDF Vault'),
            subtitle: const Text('Parses ComicInfo.xml and auto-creates .nomedia'),
            trailing: FilledButton.tonal(
              onPressed: _pickLocalVaultFolder,
              child: const Text('Pick Folder'),
            ),
          ),
        ),

        const SizedBox(height: 20),
        Text('Legal Account Sources', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        ...LegalProviders.launchAdapters.map((spec) {
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: const Icon(Icons.verified_user_outlined, color: KomaraColors.tertiaryAmber),
              title: Text(spec.name),
              subtitle: Text('${spec.mediumHint} · Encrypted on-device session'),
              trailing: OutlinedButton(
                onPressed: () => context.push(
                  '/webview?url=${Uri.encodeQueryComponent(spec.loginUrl)}&sourceId=${Uri.encodeQueryComponent(spec.id)}&title=${Uri.encodeQueryComponent(spec.name)}',
                ),
                child: const Text('Sign In'),
              ),
            ),
          );
        }),

        const SizedBox(height: 20),
        Text('Installed Extension Sources', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (bridgedSources.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'No extension sources installed. Komara ships with zero pre-installed repositories — enable opt-in support under Browse -> Repos.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          )
        else
          ...bridgedSources.map(
            (src) => Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text(src.name),
                subtitle: Text('${src.origin.badgeLabel} · ${src.lang.toUpperCase()}'),
                trailing: const Icon(Icons.chevron_right_rounded),
              ),
            ),
          ),
      ],
    );
  }
}
