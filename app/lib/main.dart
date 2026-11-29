import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workmanager/workmanager.dart';

import 'app.dart';
import 'core/database/komara_db.dart';
import 'core/state/komara_providers.dart';
import 'features/downloads/download_worker.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final db = await KomaraDatabase.openPersistent();
  await db.ensureInitialized();

  if (Platform.isAndroid || Platform.isIOS) {
    try {
      await Workmanager().initialize(komaraWorkmanagerDispatcher);
    } catch (_) {
      // Safe fallback on desktop / test runners
    }
  }

  runApp(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
      ],
      child: const KomaraApp(),
    ),
  );
}
