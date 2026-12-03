import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/komico_theme.dart';
import '../fetcher/extension_source.dart';
import '../fetcher/fetcher_providers.dart';
import '../fetcher/mihon_source.dart';
import '../manager/deduplicator.dart';
import '../manager/manager_providers.dart';
import '../manager/models.dart';
import '../reader/reader_screen.dart';
import 'cloudflare_webview.dart';

/// Shared request provider so Home Search icon and Clips "Read Now" can jump
/// straight into Browse Global Search with a prefilled query.
final pendingGlobalSearchProvider = StateProvider<String?>((ref) => null);

/// Shared sub-tab provider (0: Sources, 1: Extensions, 2: Repositories) so Settings
/// can jump directly into Browse -> Repositories.
final browseSubTabProvider = StateProvider<int>((ref) => 0);

/// Tab 3: Browse (Section 8.5) — 3 Spacious Sub-Views: Sources, Extensions, Repositories.
/// Never writes directly to cloud or local storage; all mutations pass through Manager.
class BrowseScreen extends ConsumerStatefulWidget {
  const BrowseScreen({super.key});

  @override
  ConsumerState<BrowseScreen> createState() => _BrowseScreenState();
}

class _BrowseScreenState extends ConsumerState<BrowseScreen> {
  final TextEditingController _searchController = TextEditingController();

  bool _isSearching = false;
  bool _hasSearched = false;
  List<CanonicalSeriesGroup> _searchResults = const [];

  bool _loadingExtensions = false;
  final Set<String> _installingIds = <String>{};
  List<RepoExtensionEntry> _repoExtensions = const [];
  List<InstalledMihonDescriptor> _installedMihon = const [];

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadExtensionCatalog);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _runGlobalSearch(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _hasSearched = false;
        _searchResults = const [];
      });
      return;
    }
    ref.read(browseSubTabProvider.notifier).state = 0;
    setState(() {
      _isSearching = true;
      _hasSearched = true;
    });
    try {
      final sources = await ref.read(activeSourcesProvider.future);
      final results = await ref.read(fetcherEngineProvider).globalSearch(
            query: trimmed,
            sources: sources,
          );
      if (mounted) setState(() => _searchResults = results);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Search failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSearching = false);
    }
  }

  Future<void> _loadExtensionCatalog() async {
    setState(() => _loadingExtensions = true);
    try {
      final repos = ref.read(komicoManagerProvider).repositories;
      final fetcher = ref.read(fetcherEngineProvider);
      final installed = await ref.read(mihonBridgeProvider).listInstalledExtensions();

      final allEntries = <RepoExtensionEntry>[];
      for (final repo in repos.where((r) => r.enabled)) {
        try {
          allEntries.addAll(await fetcher.fetchRepositoryExtensions(repo));
        } catch (_) {}
      }

      if (mounted) {
        setState(() {
          _installedMihon = installed;
          _repoExtensions = allEntries;
        });
      }
    } finally {
      if (mounted) setState(() => _loadingExtensions = false);
    }
  }

  Future<void> _openGroupedSeries(CanonicalSeriesGroup group) async {
    if (group.sources.length == 1) {
      await _openSeriesDetail(group.sources.first, group.canonicalId);
      return;
    }

    final selected = await showModalBottomSheet<SeriesCandidate>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Choose Source', style: Theme.of(ctx).textTheme.headlineMedium),
            const SizedBox(height: 6),
            Text(group.title, style: Theme.of(ctx).textTheme.bodyMedium),
            const SizedBox(height: 16),
            ...group.sources.map(
              (candidate) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: GlassPanel(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  onTap: () => Navigator.of(ctx).pop(candidate),
                  child: Row(
                    children: [
                      const Icon(Icons.extension_rounded, size: 22),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(candidate.sourceName, style: Theme.of(ctx).textTheme.titleMedium),
                      ),
                      const Icon(Icons.chevron_right_rounded),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    if (selected != null && mounted) {
      await _openSeriesDetail(selected, group.canonicalId);
    }
  }

  Future<void> _openSeriesDetail(SeriesCandidate candidate, String canonicalId) async {
    final sources = await ref.read(activeSourcesProvider.future);
    final source = sources.where((s) => s.id == candidate.sourceId).firstOrNull;
    if (source == null || !mounted) return;

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SeriesDetailScreen(
          source: source,
          canonicalId: canonicalId,
          seriesUrl: candidate.seriesUrl,
          initialTitle: candidate.title,
          initialCoverUrl: candidate.coverUrl,
        ),
      ),
    );
  }

  Future<void> _showAddRepositoryDialog() async {
    final nameCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    var repoType = 'mihon';
    String? urlError;

    bool? added;
    try {
      added = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setSheetState) => Padding(
            padding: EdgeInsets.fromLTRB(
              24,
              20,
              24,
              MediaQuery.of(ctx).viewInsets.bottom + 28,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Add Repository', style: Theme.of(ctx).textTheme.headlineMedium),
                const SizedBox(height: 16),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Repository Name', hintText: 'e.g. Community Repo'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: urlCtrl,
                  keyboardType: TextInputType.url,
                  onChanged: (_) {
                    if (urlError != null) setSheetState(() => urlError = null);
                  },
                  decoration: InputDecoration(
                    labelText: 'Index URL (index.min.json)',
                    hintText: 'https://example.org/index.min.json',
                    errorText: urlError,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: ChoiceChip(
                        label: const Text('Mihon APK'),
                        selected: repoType == 'mihon',
                        onSelected: (_) => setSheetState(() => repoType = 'mihon'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ChoiceChip(
                        label: const Text('Mangayomi'),
                        selected: repoType == 'mangayomi',
                        onSelected: (_) => setSheetState(() => repoType = 'mangayomi'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                ElevatedButton(
                  onPressed: () async {
                    final rawUrl = urlCtrl.text.trim();
                    final parsed = Uri.tryParse(rawUrl);
                    if (parsed == null || parsed.scheme != 'https' || parsed.host.isEmpty) {
                      setSheetState(() => urlError = 'Enter a valid https:// repository index URL.');
                      return;
                    }
                    final repo = RepositoryConfig(
                      id: 'repo_${DateTime.now().millisecondsSinceEpoch}',
                      name: nameCtrl.text.trim().isEmpty ? parsed.host : nameCtrl.text.trim(),
                      indexUrl: rawUrl,
                      repoType: repoType,
                      enabled: true,
                      lastRefreshedAt: DateTime.now().toUtc(),
                    );
                    await ref.read(komicoManagerProvider.notifier).addOrUpdateRepository(repo);
                    if (ctx.mounted) Navigator.of(ctx).pop(true);
                  },
                  child: const Text('Add Repository'),
                ),
              ],
            ),
          ),
        ),
      );
    } finally {
      nameCtrl.dispose();
      urlCtrl.dispose();
    }

    if (added == true) {
      await _loadExtensionCatalog();
    }
  }

  @override
  Widget build(BuildContext context) {
    final pendingQuery = ref.watch(pendingGlobalSearchProvider);
    if (pendingQuery != null && pendingQuery.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref.read(pendingGlobalSearchProvider.notifier).state = null;
        _searchController.text = pendingQuery;
        _runGlobalSearch(pendingQuery);
      });
    }

    final subTab = ref.watch(browseSubTabProvider);
    final uiScale = ref.watch(uiScaleProvider);
    final spacing = KomicoSpacing(uiScale);
    final accent = Color(ref.watch(komicoManagerProvider.select((s) => s.preferences.accentColorValue)));

    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: [
          // Minimal collapsible header — zero clutter, no [?] icons.
          SliverAppBar(
            floating: true,
            snap: true,
            backgroundColor: Colors.transparent,
            elevation: 0,
            toolbarHeight: 64,
            titleSpacing: spacing.horizontalPadding,
            title: Text('Browse', style: Theme.of(context).textTheme.headlineMedium),
          ),

          // Sub-view segmented pill switcher: Sources | Extensions | Repositories
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: spacing.horizontalPadding),
              child: GlassPanel(
                padding: const EdgeInsets.all(6),
                borderRadius: 18,
                child: Row(
                  children: [
                    _SubTabButton(
                      label: 'Sources',
                      selected: subTab == 0,
                      accent: accent,
                      onTap: () => ref.read(browseSubTabProvider.notifier).state = 0,
                    ),
                    _SubTabButton(
                      label: 'Extensions',
                      selected: subTab == 1,
                      accent: accent,
                      onTap: () => ref.read(browseSubTabProvider.notifier).state = 1,
                    ),
                    _SubTabButton(
                      label: 'Repositories',
                      selected: subTab == 2,
                      accent: accent,
                      onTap: () => ref.read(browseSubTabProvider.notifier).state = 2,
                    ),
                  ],
                ),
              ),
            ),
          ),

          const SliverToBoxAdapter(child: SizedBox(height: 20)),

          if (subTab == 0) ..._buildSourcesSlivers(spacing, accent),
          if (subTab == 1) ..._buildExtensionsSlivers(spacing, accent),
          if (subTab == 2) ..._buildRepositoriesSlivers(spacing, accent),

          const SliverToBoxAdapter(child: SizedBox(height: 112)),
        ],
      ),
    );
  }

  List<Widget> _buildSourcesSlivers(KomicoSpacing spacing, Color accent) {
    final sourcesAsync = ref.watch(activeSourcesProvider);

    return [
      // Global Search Bar
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: spacing.horizontalPadding),
          child: TextField(
            controller: _searchController,
            textInputAction: TextInputAction.search,
            onChanged: (value) {
              if (value.trim().isEmpty && _hasSearched) {
                setState(() {
                  _hasSearched = false;
                  _searchResults = const [];
                });
              } else {
                setState(() {});
              }
            },
            onSubmitted: _runGlobalSearch,
            decoration: InputDecoration(
              hintText: 'Global search across all enabled sources…',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        _searchController.clear();
                        setState(() {
                          _hasSearched = false;
                          _searchResults = const [];
                        });
                      },
                    )
                  : null,
            ),
          ),
        ),
      ),

      const SliverToBoxAdapter(child: SizedBox(height: 20)),

      if (_isSearching)
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          ),
        )
      else if (_hasSearched && _searchResults.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: spacing.horizontalPadding),
            child: GlassPanel(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('No results found', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 6),
                  Text(
                    'No titles matched "${_searchController.text.trim()}" across your enabled sources.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: () {
                      _searchController.clear();
                      setState(() {
                        _hasSearched = false;
                        _searchResults = const [];
                      });
                    },
                    child: const Text('Clear Search'),
                  ),
                ],
              ),
            ),
          ),
        )
      else if (_searchResults.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: spacing.horizontalPadding),
            child: Text(
              'Search Results (${_searchResults.length})',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 12)),
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: spacing.horizontalPadding),
          sliver: SliverList.separated(
            itemCount: _searchResults.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final group = _searchResults[index];
              return GlassPanel(
                padding: const EdgeInsets.all(14),
                onTap: () => _openGroupedSeries(group),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox(
                        width: 58,
                        height: 82,
                        child: group.coverUrl != null && group.coverUrl!.startsWith('http')
                            ? CachedNetworkImage(imageUrl: group.coverUrl!, fit: BoxFit.cover)
                            : Container(
                                color: Colors.white10,
                                child: const Icon(Icons.menu_book_rounded),
                              ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            group.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${group.format.displayName} • ${group.sources.length} source${group.sources.length == 1 ? '' : 's'}',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded),
                  ],
                ),
              );
            },
          ),
        ),
      ] else
        sourcesAsync.when(
          data: (sources) {
            final groupedByLang = <String, List<ExtensionSource>>{};
            for (final s in sources) {
              groupedByLang.putIfAbsent(s.lang.toUpperCase(), () => []).add(s);
            }
            final langs = groupedByLang.keys.toList()..sort();

            return SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: spacing.horizontalPadding),
              sliver: SliverList.builder(
                itemCount: langs.length,
                itemBuilder: (context, i) {
                  final lang = langs[i];
                  final items = groupedByLang[lang]!;
                  return Padding(
                    padding: EdgeInsets.only(bottom: spacing.sectionGap * 0.7),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(lang, style: Theme.of(context).textTheme.titleMedium?.copyWith(color: accent)),
                        const SizedBox(height: 10),
                        ...items.map(
                          (source) => Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: GlassPanel(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => SourceCatalogScreen(source: source),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    source.type == ExtensionType.local
                                        ? Icons.folder_zip_rounded
                                        : Icons.public_rounded,
                                    color: accent,
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(source.name, style: Theme.of(context).textTheme.titleMedium),
                                        Text(
                                          _typeBadge(source.type),
                                          style: Theme.of(context).textTheme.bodyMedium,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Icon(Icons.chevron_right_rounded),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            );
          },
          loading: () => const SliverToBoxAdapter(
            child: Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator())),
          ),
          error: (e, _) => SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(spacing.horizontalPadding),
              child: Text('Could not load sources: $e'),
            ),
          ),
        ),
    ];
  }

  List<Widget> _buildExtensionsSlivers(KomicoSpacing spacing, Color accent) {
    final installedScripts = ref.watch(komicoManagerProvider.select((s) => s.installedScripts));
    final installedByPkg = {for (final m in _installedMihon) m.pkgName: m};
    final installedScriptIds = {for (final s in installedScripts) s.id: s};

    final updates = <RepoExtensionEntry>[];
    final available = <RepoExtensionEntry>[];

    for (final entry in _repoExtensions) {
      if (entry.repoType == 'mihon') {
        final existing = installedByPkg[entry.pkgName];
        if (existing != null && entry.versionCode > existing.versionCode) {
          updates.add(entry);
        } else if (existing == null) {
          available.add(entry);
        }
      } else {
        final existing = installedScriptIds[entry.pkgName];
        if (existing != null && entry.version != existing.version) {
          updates.add(entry);
        } else if (existing == null) {
          available.add(entry);
        }
      }
    }

    return [
      if (_loadingExtensions)
        const SliverToBoxAdapter(
          child: Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
        )
      else
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: spacing.horizontalPadding),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              Text('Installed (${_installedMihon.length + installedScripts.length})',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 10),
              if (_installedMihon.isEmpty && installedScripts.isEmpty)
                GlassPanel(
                  padding: const EdgeInsets.all(18),
                  child: Text(
                    'No external extensions installed yet. Add a repository under Repositories to install Mihon or Mangayomi extensions.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ..._installedMihon.map(
                (m) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: GlassPanel(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(m.name, style: Theme.of(context).textTheme.titleMedium),
                              Text('Mihon APK • ${m.lang.toUpperCase()} • v${m.versionName}',
                                  style: Theme.of(context).textTheme.bodyMedium),
                            ],
                          ),
                        ),
                        const Icon(Icons.check_circle_rounded, color: Colors.greenAccent),
                      ],
                    ),
                  ),
                ),
              ),
              ...installedScripts.map(
                (s) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: GlassPanel(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(s.name, style: Theme.of(context).textTheme.titleMedium),
                              Text('${s.engineType} • ${s.lang.toUpperCase()} • v${s.version}',
                                  style: Theme.of(context).textTheme.bodyMedium),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Remove extension',
                          onPressed: () =>
                              ref.read(komicoManagerProvider.notifier).removeScriptExtension(s.id),
                          icon: const Icon(Icons.delete_outline_rounded),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (updates.isNotEmpty) ...[
                SizedBox(height: spacing.sectionGap),
                Text('Update Available (${updates.length})', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 10),
                ...updates.map((e) => _buildInstallableRow(e, buttonLabel: 'Update', accent: accent)),
              ],
              if (available.isNotEmpty) ...[
                SizedBox(height: spacing.sectionGap),
                Text('Available (${available.length})', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 10),
                ...available.map((e) => _buildInstallableRow(e, buttonLabel: 'Install', accent: accent)),
              ],
            ]),
          ),
        ),
    ];
  }

  Widget _buildInstallableRow(RepoExtensionEntry entry, {required String buttonLabel, required Color accent}) {
    final installKey = '${entry.repoId}:${entry.pkgName}';
    final isInstalling = _installingIds.contains(installKey);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassPanel(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(entry.name, style: Theme.of(context).textTheme.titleMedium),
                  Text('${entry.repoType.toUpperCase()} • ${entry.lang.toUpperCase()} • v${entry.version}',
                      style: Theme.of(context).textTheme.bodyMedium),
                ],
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(minimumSize: const Size(88, 48), backgroundColor: accent),
              onPressed: isInstalling
                  ? null
                  : () async {
                      setState(() => _installingIds.add(installKey));
                      try {
                        final fetcher = ref.read(fetcherEngineProvider);
                        if (entry.repoType == 'mihon') {
                          await fetcher.installMihonExtension(entry);
                        } else {
                          final script = await fetcher.downloadMangayomiScript(entry);
                          await ref.read(komicoManagerProvider.notifier).installScriptExtension(script);
                        }
                        ref.invalidate(activeSourcesProvider);
                        await _loadExtensionCatalog();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('${entry.name} installed.')),
                          );
                        }
                      } catch (e) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Install failed for ${entry.name}: $e')),
                          );
                        }
                      } finally {
                        if (mounted) setState(() => _installingIds.remove(installKey));
                      }
                    },
              child: isInstalling
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : Text(buttonLabel),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildRepositoriesSlivers(KomicoSpacing spacing, Color accent) {
    final repos = ref.watch(komicoManagerProvider.select((s) => s.repositories));

    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: spacing.horizontalPadding),
          child: Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _showAddRepositoryDialog,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add Repo'),
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: _loadExtensionCatalog,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Refresh'),
              ),
            ],
          ),
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 16)),
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: spacing.horizontalPadding),
        sliver: repos.isEmpty
            ? SliverToBoxAdapter(
                child: GlassPanel(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    'No extension repositories added. Komico ships clean with zero pre-installed third-party repos.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              )
            : SliverList.separated(
                itemCount: repos.length,
                separatorBuilder: (_, __) => const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  final repo = repos[index];
                  return GlassPanel(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(repo.name, style: Theme.of(context).textTheme.titleMedium),
                              const SizedBox(height: 4),
                              Text(
                                repo.indexUrl,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                        Switch(
                          value: repo.enabled,
                          activeColor: accent,
                          onChanged: (enabled) async {
                            await ref.read(komicoManagerProvider.notifier).addOrUpdateRepository(
                                  RepositoryConfig(
                                    id: repo.id,
                                    name: repo.name,
                                    indexUrl: repo.indexUrl,
                                    repoType: repo.repoType,
                                    enabled: enabled,
                                    lastRefreshedAt: DateTime.now().toUtc(),
                                  ),
                                );
                            await _loadExtensionCatalog();
                          },
                        ),
                        IconButton(
                          tooltip: 'Remove repository',
                          icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: () async {
                            await ref.read(komicoManagerProvider.notifier).removeRepository(repo.id);
                            await _loadExtensionCatalog();
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
    ];
  }

  String _typeBadge(ExtensionType type) => switch (type) {
        ExtensionType.mihon => 'Mihon Extension (Primary)',
        ExtensionType.mangayomiDart => 'Mangayomi Dart (Secondary)',
        ExtensionType.mangayomiJs => 'Mangayomi JavaScript (Secondary)',
        ExtensionType.local => 'Local .cbz / .cbr / .epub Vault',
      };
}

class _SubTabButton extends StatelessWidget {
  const _SubTabButton({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? accent : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: selected ? KomicoPalette.textPrimary : KomicoPalette.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

/// Browses Popular & Latest titles for a single ExtensionSource with automatic
/// Cloudflare WebView bypass & retry.
class SourceCatalogScreen extends ConsumerStatefulWidget {
  const SourceCatalogScreen({super.key, required this.source});

  final ExtensionSource source;

  @override
  ConsumerState<SourceCatalogScreen> createState() => _SourceCatalogScreenState();
}

class _SourceCatalogScreenState extends ConsumerState<SourceCatalogScreen> {
  bool _loading = true;
  bool _showLatest = false;
  String? _error;
  List<SeriesItem> _items = const [];

  @override
  void initState() {
    super.initState();
    _loadCatalog();
  }

  Future<void> _loadCatalog() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = _showLatest
          ? await widget.source.getLatest(1)
          : await widget.source.getPopular(1);
      if (mounted) setState(() => _items = raw);
    } on CloudflareChallengeSignal catch (cf) {
      if (!mounted) return;
      final solved = await CloudflareWebViewDialog.solve(
        context,
        targetUrl: cf.targetUrl,
        mihonBridge: ref.read(mihonBridgeProvider),
      );
      if (solved && mounted) {
        await _loadCatalog();
        return;
      }
      if (mounted) setState(() => _error = 'Cloudflare verification cancelled.');
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KomicoPalette.canvas,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(widget.source.name),
        actions: [
          TextButton(
            onPressed: _loading
                ? null
                : () {
                    setState(() => _showLatest = !_showLatest);
                    _loadCatalog();
                  },
            child: Text(_showLatest ? 'Latest' : 'Popular'),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        ElevatedButton(onPressed: _loadCatalog, child: const Text('Retry')),
                      ],
                    ),
                  ),
                )
              : _items.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: GlassPanel(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('No titles available', style: Theme.of(context).textTheme.titleMedium),
                              const SizedBox(height: 8),
                              Text(
                                'This source returned no items for ${_showLatest ? 'Latest' : 'Popular'}.',
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                              const SizedBox(height: 14),
                              ElevatedButton(onPressed: _loadCatalog, child: const Text('Refresh')),
                            ],
                          ),
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _loadCatalog,
                      child: GridView.builder(
                        padding: const EdgeInsets.all(20),
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          childAspectRatio: 0.66,
                          crossAxisSpacing: 16,
                          mainAxisSpacing: 18,
                        ),
                        itemCount: _items.length,
                        itemBuilder: (context, index) {
                          final item = _items[index];
                          final canonicalId = SeriesDeduplicator.computeCanonicalId(
                            SeriesDeduplicator.normalizeTitle(item.title),
                          );
                          return GlassPanel(
                            padding: EdgeInsets.zero,
                            borderRadius: 16,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => SeriesDetailScreen(
                                  source: widget.source,
                                  canonicalId: canonicalId,
                                  seriesUrl: item.seriesUrl,
                                  initialTitle: item.title,
                                  initialCoverUrl: item.coverUrl,
                                ),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: item.coverUrl != null && item.coverUrl!.startsWith('http')
                                      ? CachedNetworkImage(imageUrl: item.coverUrl!, fit: BoxFit.cover)
                                      : Container(
                                          color: Colors.white10,
                                          child: const Icon(Icons.menu_book_rounded, size: 36),
                                        ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: Text(
                                    item.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context).textTheme.titleMedium,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
    );
  }
}

/// Series Detail view launching the isolated Reader and delegating library & download
/// actions strictly to Manager.
class SeriesDetailScreen extends ConsumerStatefulWidget {
  const SeriesDetailScreen({
    super.key,
    required this.source,
    required this.canonicalId,
    required this.seriesUrl,
    required this.initialTitle,
    this.initialCoverUrl,
  });

  final ExtensionSource source;
  final String canonicalId;
  final String seriesUrl;
  final String initialTitle;
  final String? initialCoverUrl;

  @override
  ConsumerState<SeriesDetailScreen> createState() => _SeriesDetailScreenState();
}

class _SeriesDetailScreenState extends ConsumerState<SeriesDetailScreen> {
  SeriesDetail? _detail;
  List<ChapterItem> _chapters = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rawDetail = await widget.source.getDetails(widget.seriesUrl);
      final enriched = await ref.read(anilistFallbackProvider).enrichSeriesDetailIfNeeded(rawDetail);
      final chapters = await widget.source.getChapters(widget.seriesUrl);
      if (mounted) {
        setState(() {
          _detail = enriched;
          _chapters = chapters;
        });
      }
    } on CloudflareChallengeSignal catch (cf) {
      if (!mounted) return;
      final solved = await CloudflareWebViewDialog.solve(
        context,
        targetUrl: cf.targetUrl,
        mihonBridge: ref.read(mihonBridgeProvider),
      );
      if (solved && mounted) {
        await _load();
        return;
      }
      setState(() => _error = 'Cloudflare verification cancelled.');
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openChapter(int index) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => KomicoReaderScreen(
          source: widget.source,
          canonicalId: widget.canonicalId,
          seriesTitle: _detail?.title ?? widget.initialTitle,
          seriesUrl: widget.seriesUrl,
          coverUrl: _detail?.coverUrl ?? widget.initialCoverUrl,
          chapters: _chapters,
          initialChapterIndex: index,
          initialPageIndex: 0,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(komicoManagerProvider.select((s) => s.library));
    final inLibrary = library.any(
      (e) => e.canonicalId == widget.canonicalId && e.sourceId == widget.source.id,
    );
    final cover = _detail?.coverUrl ?? widget.initialCoverUrl;
    final title = _detail?.title.isNotEmpty == true ? _detail!.title : widget.initialTitle;

    return Scaffold(
      backgroundColor: KomicoPalette.canvas,
      body: KomicoAmbientBackground(
        child: CustomScrollView(
          slivers: [
            SliverAppBar(
              floating: true,
              backgroundColor: Colors.transparent,
              elevation: 0,
              title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: SizedBox(
                            width: 112,
                            height: 164,
                            child: cover != null && cover.startsWith('http')
                                ? CachedNetworkImage(imageUrl: cover, fit: BoxFit.cover)
                                : Container(
                                    color: Colors.white10,
                                    child: const Icon(Icons.menu_book_rounded, size: 40),
                                  ),
                          ),
                        ),
                        const SizedBox(width: 18),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(title, style: Theme.of(context).textTheme.headlineMedium),
                              const SizedBox(height: 8),
                              if (_detail?.author != null)
                                Text(_detail!.author!, style: Theme.of(context).textTheme.bodyMedium),
                              const SizedBox(height: 6),
                              Text(
                                '${widget.source.name} • ${_detail?.format.displayName ?? 'Series'}',
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                              const SizedBox(height: 14),
                              ElevatedButton.icon(
                                onPressed: () async {
                                  final manager = ref.read(komicoManagerProvider.notifier);
                                  if (inLibrary) {
                                    await manager.removeFromLibrary(widget.canonicalId, widget.source.id);
                                  } else {
                                    await manager.saveToLibrary(
                                      LibraryEntry(
                                        canonicalId: widget.canonicalId,
                                        sourceId: widget.source.id,
                                        seriesUrl: widget.seriesUrl,
                                        title: title,
                                        shelf: 'Reading',
                                        coverUrl: cover,
                                        format: _detail?.format ?? ContentFormat.manga,
                                        addedAt: DateTime.now().toUtc(),
                                      ),
                                    );
                                  }
                                },
                                icon: Icon(inLibrary ? Icons.bookmark_rounded : Icons.bookmark_add_outlined),
                                label: Text(inLibrary ? 'In Library' : 'Add to Library'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (_detail?.description != null && _detail!.description!.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      GlassPanel(
                        padding: const EdgeInsets.all(16),
                        child: Text(_detail!.description!, style: Theme.of(context).textTheme.bodyMedium),
                      ),
                    ],
                    const SizedBox(height: 24),
                    Text('Chapters (${_chapters.length})', style: Theme.of(context).textTheme.titleLarge),
                  ],
                ),
              ),
            ),
            if (_loading)
              const SliverToBoxAdapter(
                child: Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
              )
            else if (_error != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(_error!, style: const TextStyle(color: Color(0xFFFFB4AB))),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 48),
                sliver: SliverList.separated(
                  itemCount: _chapters.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final ch = _chapters[index];
                    return GlassPanel(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      onTap: () => _openChapter(index),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(ch.name, style: Theme.of(context).textTheme.titleMedium),
                                if (ch.scanlator != null && ch.scanlator!.isNotEmpty)
                                  Text(ch.scanlator!, style: Theme.of(context).textTheme.bodyMedium),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Download chapter',
                            icon: const Icon(Icons.download_rounded),
                            onPressed: () {
                              ref.read(komicoManagerProvider.notifier).enqueueChapterDownload(
                                    canonicalId: widget.canonicalId,
                                    sourceId: widget.source.id,
                                    seriesTitle: title,
                                    chapterUrl: ch.chapterUrl,
                                    chapterTitle: ch.name,
                                    chapterNumber: ch.chapterNumber,
                                    resolveImageUrls: () async {
                                      final pages = await widget.source.getPages(ch.chapterUrl);
                                      return pages
                                          .map((p) => p.imageUrl)
                                          .whereType<String>()
                                          .where((u) => u.startsWith('http'))
                                          .toList();
                                    },
                                  );
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Queued ${ch.name} for offline reading')),
                              );
                            },
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
