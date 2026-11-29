import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/models.dart';
import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';

/// Category & Hidden Biometric Category Manager Bottom Sheet (Section 4.2 C).
class CategoryManagerSheet extends ConsumerStatefulWidget {
  const CategoryManagerSheet({super.key});

  @override
  ConsumerState<CategoryManagerSheet> createState() => _CategoryManagerSheetState();
}

class _CategoryManagerSheetState extends ConsumerState<CategoryManagerSheet> {
  final TextEditingController _nameCtrl = TextEditingController();
  bool _hidden = false;

  Future<void> _addCategory() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    final db = ref.read(databaseProvider);
    final existing = await db.getCategories(includeHidden: true);
    final id = 'cat_${DateTime.now().millisecondsSinceEpoch}';
    await db.upsertCategory(
      CategoryRecord(
        categoryId: id,
        name: name,
        sortOrder: existing.length,
        isHidden: _hidden,
      ),
    );
    _nameCtrl.clear();
    setState(() => _hidden = false);
    ref.read(libraryRefreshTickProvider.notifier).state++;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final catsAsync = ref.watch(categoriesProvider);
    final settings = ref.watch(settingsProvider);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, MediaQuery.of(context).viewInsets.bottom + 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('Categories & Vaults', style: Theme.of(context).textTheme.titleLarge)),
                TextButton.icon(
                  icon: Icon(
                    settings.showHiddenCategoriesUnlocked ? Icons.lock_open_rounded : Icons.fingerprint_rounded,
                    size: 18,
                  ),
                  label: Text(settings.showHiddenCategoriesUnlocked ? 'Lock Hidden' : 'Unlock Hidden'),
                  onPressed: () async {
                    if (settings.showHiddenCategoriesUnlocked) {
                      await ref
                          .read(settingsProvider.notifier)
                          .update((s) => s.copyWith(showHiddenCategoriesUnlocked: false));
                    } else {
                      final ok = await ref
                          .read(platformBridgeProvider)
                          .authenticateBiometric(reason: 'Unlock hidden Shelf categories');
                      if (ok) {
                        await ref
                            .read(settingsProvider.notifier)
                            .update((s) => s.copyWith(showHiddenCategoriesUnlocked: true));
                      }
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'New category name',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: _addCategory, child: const Text('Add')),
              ],
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _hidden,
              onChanged: (v) => setState(() => _hidden = v ?? false),
              title: const Text('Hidden Category (requires Biometric/PIN to view)'),
            ),
            const Divider(),
            Flexible(
              child: catsAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => Text('Error: $e'),
                data: (cats) => ListView.builder(
                  shrinkWrap: true,
                  itemCount: cats.length,
                  itemBuilder: (_, idx) {
                    final c = cats[idx];
                    return ListTile(
                      leading: Icon(
                        c.isHidden ? Icons.lock_outline_rounded : Icons.label_outline_rounded,
                        color: c.isHidden ? KomaraColors.tertiaryAmber : null,
                      ),
                      title: Text(c.name),
                      trailing: c.categoryId == 'default'
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.delete_outline_rounded),
                              onPressed: () async {
                                await ref.read(databaseProvider).deleteCategory(c.categoryId);
                                ref.read(libraryRefreshTickProvider.notifier).state++;
                              },
                            ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
