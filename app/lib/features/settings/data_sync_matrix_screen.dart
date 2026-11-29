import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/backup/csv_importers.dart';
import '../../core/backup/komara_backup_service.dart';
import '../../core/backup/tachibk_codec.dart';
import '../../core/database/models.dart';
import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';
import '../../core/theme/typography.dart';

/// Elaborate Data & Sync Hub (`/settings/data_sync` — Section 4.2 F & 8.2).
/// - Connected Tracker cards with live rate-limit health pills
/// - Granular Local-Only vs. Trackers vs. Social Policy Matrix
/// - Universal Import/Export (`.tachibk`, `komara_backup.zip`, MAL XML, Kenmei CSV, LoCG CSV)
/// - Auto-Backup Scheduler & SQLite VACUUM Storage Maintenance
class DataSyncMatrixScreen extends ConsumerStatefulWidget {
  const DataSyncMatrixScreen({super.key});

  @override
  ConsumerState<DataSyncMatrixScreen> createState() => _DataSyncMatrixScreenState();
}

class _DataSyncMatrixScreenState extends ConsumerState<DataSyncMatrixScreen> {
  ConflictStrategy _strategy = ConflictStrategy.mergeHighest;
  bool _selLibrary = true;
  bool _selCategories = true;
  bool _selHistory = true;
  bool _selTrackers = true;
  bool _selRepos = true;
  bool _selSettings = true;

  Future<void> _exportKomaraZip() async {
    final bytes = await ref.read(backupServiceProvider).exportKomaraZip();
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, 'komara_backup_${DateTime.now().millisecondsSinceEpoch}.zip');
    await File(path).writeAsBytes(bytes);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Exported lossless backup (${bytes.length} bytes) to $path')),
    );
  }

  Future<void> _exportTachibk() async {
    final db = ref.read(databaseProvider);
    final works = await db.getAllWorks(shelfOnly: true);
    final allUnits = <UnitRecord>[];
    for (final w in works) {
      allUnits.addAll(await db.getUnitsForWork(w.workKey));
    }
    final cats = await db.getCategories();
    final bytes = TachibkCodec.encode(
      TachibkBundle(works: works, units: allUnits, categories: cats),
    );
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, 'komara_export_${DateTime.now().millisecondsSinceEpoch}.tachibk');
    await File(path).writeAsBytes(bytes);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Exported .tachibk (${bytes.length} bytes) to $path')),
    );
  }

  Future<void> _importUniversalFile() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['zip', 'tachibk', 'xml', 'csv', 'json'],
    );
    if (res == null || res.files.single.path == null) return;
    final file = File(res.files.single.path!);
    final ext = p.extension(file.path).toLowerCase();
    final db = ref.read(databaseProvider);

    if (ext == '.zip') {
      final report = await ref.read(backupServiceProvider).restoreKomaraZip(
            await file.readAsBytes(),
            selection: BackupSelection(
              library: _selLibrary,
              categoriesAndTags: _selCategories,
              history: _selHistory,
              trackerLinks: _selTrackers,
              repoUrls: _selRepos,
              settings: _selSettings,
            ),
            strategy: _strategy,
          );
      ref.read(libraryRefreshTickProvider.notifier).state++;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Restored ${report.worksRestored} series, ${report.unitsRestored} chapters, ${report.categoriesRestored} categories.',
          ),
        ),
      );
      return;
    }

    if (ext == '.tachibk') {
      final bundle = TachibkCodec.decode(await file.readAsBytes());
      for (final c in bundle.categories) {
        await db.upsertCategory(c);
      }
      for (final w in bundle.works) {
        await db.upsertWork(w);
      }
      await db.upsertUnits(bundle.units);
      ref.read(libraryRefreshTickProvider.notifier).state++;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Imported ${bundle.works.length} series from .tachibk')),
      );
      return;
    }

    final text = await file.readAsString();
    final imported = switch (ext) {
      '.xml' => ExternalLibraryImporters.importMalXml(text),
      '.json' => ExternalLibraryImporters.importKotatsuJson(text),
      '.csv' => text.toLowerCase().contains('publisher')
          ? ExternalLibraryImporters.importLeagueOfComicGeeksCsv(text)
          : ExternalLibraryImporters.importKenmeiCsv(text),
      _ => const <WorkRecord>[],
    };
    for (final w in imported) {
      await db.upsertWork(w);
    }
    ref.read(libraryRefreshTickProvider.notifier).state++;
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Imported ${imported.length} works from $ext')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final policiesAsync = ref.watch(syncPoliciesProvider);
    final rateLimit = ref.watch(rateLimitStatusProvider);
    final settings = ref.watch(settingsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Data & Sync Hub')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Connected Trackers', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.sync_rounded, color: KomaraColors.primaryVermilion),
              title: const Text('AniList GraphQL v2 (PKCE)'),
              subtitle: Text(
                'Rate-limit quota: ${rateLimit.remaining}/${rateLimit.limit} req/min${rateLimit.isDegraded ? ' (degraded throttle active)' : ''}',
                style: KomaraTypography.numericStyle(Theme.of(context).textTheme.bodySmall),
              ),
              trailing: Chip(
                label: Text(rateLimit.remaining > 10 ? 'Healthy' : 'Throttled'),
                visualDensity: VisualDensity.compact,
              ),
            ),
          ),
          const SizedBox(height: 8),
          const Card(
            child: ListTile(
              leading: Icon(Icons.auto_awesome_mosaic_outlined),
              title: Text('MyAnimeList v2 + Jikan / Kitsu / MangaDex / ComicVine'),
              subtitle: Text('Multi-tracker adapters & Western Comic run metadata active'),
            ),
          ),

          const SizedBox(height: 22),
          Text('Local-Only vs. Synced Policy Matrix',
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            'Decide per field what stays strictly local on device, syncs to trackers, or publishes to your social profile.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 10),
          policiesAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Text('Error: $e'),
            data: (policies) => Card(
              child: Column(
                children: policies.map((pol) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(pol.label, style: Theme.of(context).textTheme.titleSmall),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 8,
                          children: [
                            FilterChip(
                              label: const Text('Local Only'),
                              selected: pol.localOnly,
                              onSelected: (v) async {
                                await ref.read(databaseProvider).updateSyncPolicy(
                                      pol.copyWith(
                                        localOnly: v,
                                        syncTrackers: v ? false : pol.syncTrackers,
                                        publishSocial: v ? false : pol.publishSocial,
                                      ),
                                    );
                                ref.read(libraryRefreshTickProvider.notifier).state++;
                              },
                            ),
                            FilterChip(
                              label: const Text('Trackers'),
                              selected: pol.syncTrackers && !pol.localOnly,
                              onSelected: (v) async {
                                await ref.read(databaseProvider).updateSyncPolicy(
                                      pol.copyWith(localOnly: false, syncTrackers: v),
                                    );
                                ref.read(libraryRefreshTickProvider.notifier).state++;
                              },
                            ),
                            FilterChip(
                              label: const Text('Social'),
                              selected: pol.publishSocial && !pol.localOnly,
                              onSelected: (v) async {
                                await ref.read(databaseProvider).updateSyncPolicy(
                                      pol.copyWith(localOnly: false, publishSocial: v),
                                    );
                                ref.read(libraryRefreshTickProvider.notifier).state++;
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
          ),

          const SizedBox(height: 22),
          Text('Universal Import & Export', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Conflict Resolution', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 8),
                  SegmentedButton<ConflictStrategy>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: ConflictStrategy.mergeHighest, label: Text('Merge Max')),
                      ButtonSegment(value: ConflictStrategy.overwriteLocal, label: Text('Overwrite')),
                      ButtonSegment(value: ConflictStrategy.skipExisting, label: Text('Skip')),
                    ],
                    selected: {_strategy},
                    onSelectionChanged: (s) => setState(() => _strategy = s.first),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    children: [
                      FilterChip(label: const Text('Library'), selected: _selLibrary,
                          onSelected: (v) => setState(() => _selLibrary = v)),
                      FilterChip(label: const Text('Categories'), selected: _selCategories,
                          onSelected: (v) => setState(() => _selCategories = v)),
                      FilterChip(label: const Text('History'), selected: _selHistory,
                          onSelected: (v) => setState(() => _selHistory = v)),
                      FilterChip(label: const Text('Trackers'), selected: _selTrackers,
                          onSelected: (v) => setState(() => _selTrackers = v)),
                      FilterChip(label: const Text('Repos'), selected: _selRepos,
                          onSelected: (v) => setState(() => _selRepos = v)),
                      FilterChip(label: const Text('Settings'), selected: _selSettings,
                          onSelected: (v) => setState(() => _selSettings = v)),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: _exportKomaraZip,
                        icon: const Icon(Icons.archive_outlined, size: 18),
                        label: const Text('Export komara_backup.zip'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _exportTachibk,
                        icon: const Icon(Icons.backup_outlined, size: 18),
                        label: const Text('Export .tachibk'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _importUniversalFile,
                        icon: const Icon(Icons.file_open_outlined, size: 18),
                        label: const Text('Import ZIP / .tachibk / XML / CSV'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 20),
          Text('Auto-Backup & Storage Maintenance', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                ListTile(
                  title: const Text('Auto-Backup Schedule'),
                  subtitle: Text('${settings.autoBackupFrequency} · Keep last ${settings.autoBackupMaxRetained}'),
                  trailing: DropdownButton<String>(
                    value: settings.autoBackupFrequency,
                    items: const [
                      DropdownMenuItem(value: 'Off', child: Text('Off')),
                      DropdownMenuItem(value: 'Daily', child: Text('Daily')),
                      DropdownMenuItem(value: 'Weekly', child: Text('Weekly')),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        ref.read(settingsProvider.notifier)
                            .update((s) => s.copyWith(autoBackupFrequency: v));
                      }
                    },
                  ),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.cleaning_services_outlined),
                  title: const Text('Compact Local SQLite Database (VACUUM)'),
                  subtitle: const Text('Reclaim unused pages without deleting library data'),
                  onTap: () async {
                    await ref.read(databaseProvider).vacuum();
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('SQLite VACUUM completed cleanly.')),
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
