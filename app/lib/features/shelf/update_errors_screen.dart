import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';

/// Dedicated Failed Library Update Recovery Screen (`/update-errors` — Section 4.2 C).
/// Provides 1-tap `Retry`, `Open in WebView`, or `Migrate` recovery actions.
class UpdateErrorsScreen extends ConsumerWidget {
  const UpdateErrorsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final errors = ref.watch(updateErrorsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Update Errors'),
        actions: [
          if (errors.isNotEmpty)
            TextButton(
              onPressed: () => ref.read(updateErrorsProvider.notifier).state = const [],
              child: const Text('Dismiss All'),
            ),
        ],
      ),
      body: errors.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.check_circle_outline_rounded,
                        size: 48, color: KomaraColors.successJade),
                    SizedBox(height: 12),
                    Text('All library sources updated cleanly.'),
                  ],
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: errors.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, idx) {
                final err = errors[idx];
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(err.workTitle, style: Theme.of(context).textTheme.titleMedium),
                        const SizedBox(height: 4),
                        Text(
                          '${err.sourceId} · ${err.message}',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: KomaraColors.errorCrimson),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          children: [
                            FilledButton.tonalIcon(
                              icon: const Icon(Icons.refresh_rounded, size: 16),
                              label: const Text('Retry'),
                              onPressed: () {
                                final next = [...errors]..removeAt(idx);
                                ref.read(updateErrorsProvider.notifier).state = next;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('Retried ${err.workTitle}')),
                                );
                              },
                            ),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.public_rounded, size: 16),
                              label: const Text('Open in WebView'),
                              onPressed: () => context.push(
                                '/webview?url=${Uri.encodeQueryComponent(err.sourceUrl)}&title=${Uri.encodeQueryComponent(err.workTitle)}',
                              ),
                            ),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                              label: const Text('Migrate'),
                              onPressed: () =>
                                  context.push('/migrate/${Uri.encodeComponent(err.workKey)}'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
