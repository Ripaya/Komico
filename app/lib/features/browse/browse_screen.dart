import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/database/models.dart';
import '../../core/legal_sources/authenticated_web_source.dart';
import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';
import '../shared/komara_components.dart';
import '../shared/komara_cover.dart';
import 'clips_view.dart';
import 'extensions_view.dart';
import 'repos_view.dart';

enum _BrowseSubTab { sources, extensions, repos, clips }

/// Tab 3: Browse (`/browse` — Section 4.2 D).
/// Clean sliding segmented header: Sources | Extensions | Repos | Clips (optional),
/// with smooth fade-through transitions and grouped geometric lists.
class BrowseScreen extends ConsumerStatefulWidget {
  const BrowseScreen({super.key});

  @override
  ConsumerState<BrowseScreen> createState() => _BrowseScreenState();
}

class _BrowseScreenState extends ConsumerState<BrowseScreen> {
  _BrowseSubTab _tab = _BrowseSubTab.sources;

  @override
  Widget build(BuildContext context) {
    final incognito = ref.watch(settingsProvider.select((s) => s.incognitoMode));
    final hideSocial = ref.watch(settingsProvider.select((s) => s.hideAllSocialUi));
    final showClipsPref = ref.watch(settingsProvider.select((s) => s.showClipsTab));
    final showClips = showClipsPref && !hideSocial;
    if (!showClips && _tab == _BrowseSubTab.clips) {
      _tab = _BrowseSubTab.sources;
    }

    return Scaffold(
      appBar: buildKomaraAppBar(
        context: context,
        incognito: incognito,
        title: const Text('Browse'),
        actions: [
          if (!hideSocial)
            IconButton(
              tooltip: 'Recommendation Stacks',
              icon: const Icon(Icons.layers_outlined),
              onPressed: () => context.push('/stacks'),
            ),
          if (!hideSocial)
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
            child: KomaraSegmentedBar<_BrowseSubTab>(
              segments: [
                (_BrowseSubTab.sources, 'Sources'),
                (_BrowseSubTab.extensions, 'Extensions'),
                (_BrowseSubTab.repos, 'Repos'),
                if (showClips) (_BrowseSubTab.clips, 'Clips'),
              ],
              selected: _tab,
              onChanged: (next) => setState(() => _tab = next),
            ),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: KeyedSubtree(
                key: ValueKey(_tab),
                child: switch (_tab) {
                  _BrowseSubTab.sources => _SourcesSubView(
                      onJumpToRepos: () => setState(() => _tab = _BrowseSubTab.repos),
                    ),
                  _BrowseSubTab.extensions => ExtensionsView(
                      onJumpToRepos: () => setState(() => _tab = _BrowseSubTab.repos),
                    ),
                  _BrowseSubTab.repos => const ReposView(),
                  _BrowseSubTab.clips => const ClipsView(),
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SourcesSubView extends ConsumerStatefulWidget {
  final VoidCallback onJumpToRepos;

  const _SourcesSubView({required this.onJumpToRepos});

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
    HapticFeedback.lightImpact();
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
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: KomaraSearchField(
            controller: _searchCtrl,
            hintText: 'Search AniList catalog or sources...',
            onSubmitted: (_) => _searchAniListCatalog(),
            trailing: _searchingCatalog
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : IconButton(
                    tooltip: 'Search',
                    icon: const Icon(Icons.arrow_forward_rounded, size: 20),
                    onPressed: _searchAniListCatalog,
                  ),
          ),
        ),

        if (_catalogResults.isNotEmpty) ...[
          const KomaraGroupLabel('Catalog Matches'),
          KomaraGroupedSection(
            dividerIndent: 70,
            children: _catalogResults.map((w) {
              return ListTile(
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 38,
                    height: 52,
                    child: KomaraCoverImage(
                      coverUrl: w.coverUrl,
                      title: w.title,
                      medium: w.medium,
                      memCacheWidth: 140,
                    ),
                  ),
                ),
                title: Text(w.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${w.medium.label} · ${w.status}'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () async {
                  await ref.read(databaseProvider).upsertWork(w.copyWith(inShelf: true));
                  ref.read(libraryRefreshTickProvider.notifier).state++;
                  if (!context.mounted) return;
                  context.push('/work/${Uri.encodeComponent(w.workKey)}');
                },
              );
            }).toList(),
          ),
        ],

        const KomaraGroupLabel('Local Vault'),
        KomaraGroupedSection(
          children: [
            ListTile(
              leading: const KomaraIconBadge(icon: Icons.folder_zip_outlined, highlight: true),
              title: const Text('Local CBZ / ZIP / PDF Folder'),
              subtitle: const Text('Reads ComicInfo.xml and creates .nomedia automatically'),
              trailing: FilledButton.tonal(
                onPressed: _pickLocalVaultFolder,
                child: const Text('Pick'),
              ),
            ),
          ],
        ),

        const KomaraGroupLabel('Legal Account Sources'),
        KomaraGroupedSection(
          dividerIndent: 68,
          children: LegalProviders.launchAdapters.map((spec) {
            return ListTile(
              leading: const KomaraIconBadge(
                icon: Icons.verified_user_outlined,
                color: KomaraColors.tertiaryAmber,
              ),
              title: Text(spec.name),
              subtitle: Text('${spec.mediumHint} · Keystore session'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => context.push(
                '/webview?url=${Uri.encodeQueryComponent(spec.loginUrl)}&sourceId=${Uri.encodeQueryComponent(spec.id)}&title=${Uri.encodeQueryComponent(spec.name)}',
              ),
            );
          }).toList(),
        ),

        const KomaraGroupLabel('Installed Extensions'),
        if (bridgedSources.isEmpty)
          KomaraGroupedSection(
            children: [
              ListTile(
                leading: const KomaraIconBadge(icon: Icons.extension_outlined),
                title: const Text('Clean default state'),
                subtitle: const Text('Zero pre-installed repos — opt in under Repos'),
                trailing: TextButton(
                  onPressed: widget.onJumpToRepos,
                  child: const Text('Repos'),
                ),
              ),
            ],
          )
        else
          KomaraGroupedSection(
            dividerIndent: 68,
            children: bridgedSources.map((src) {
              return ListTile(
                leading: const KomaraIconBadge(icon: Icons.public_rounded),
                title: Text(src.name),
                subtitle: Text('${src.origin.badgeLabel} · ${src.lang.toUpperCase()}'),
                trailing: const Icon(Icons.chevron_right_rounded),
              );
            }).toList(),
          ),
      ],
    );
  }
}
