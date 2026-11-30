import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komara/app.dart';
import 'package:komara/core/config/app_config.dart';
import 'package:komara/core/backup/csv_importers.dart';
import 'package:komara/core/backup/komara_backup_service.dart';
import 'package:komara/core/backup/tachibk_codec.dart';
import 'package:komara/core/database/komara_db.dart';
import 'package:komara/core/database/models.dart';
import 'package:komara/core/extensions/content_source.dart';
import 'package:komara/core/local_vault/saf_local_source.dart';
import 'package:komara/core/network/rate_limit_interceptor.dart';
import 'package:komara/core/router/app_router.dart';
import 'package:komara/core/social_crypto/ed25519_signer.dart';
import 'package:komara/core/social_crypto/gist_vault_service.dart';
import 'package:komara/core/state/komara_providers.dart';
import 'package:komara/core/theme/color_tokens.dart';
import 'package:komara/core/theme/komara_theme.dart';
import 'package:komara/features/downloads/download_worker.dart';
import 'package:komara/features/reader/color_filter.dart';
import 'package:komara/features/reader/reader_engine.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/open.dart';

DynamicLibrary _openLinuxSqlite() {
  for (final candidate in const [
    'libsqlite3.so',
    'libsqlite3.so.0',
    '/lib/x86_64-linux-gnu/libsqlite3.so.0',
    '/usr/lib/x86_64-linux-gnu/libsqlite3.so.0',
    '/usr/lib/aarch64-linux-gnu/libsqlite3.so.0',
  ]) {
    try {
      return DynamicLibrary.open(candidate);
    } catch (_) {
      // Try next library candidate.
    }
  }
  return DynamicLibrary.open('libsqlite3.so');
}

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    open.overrideFor(OperatingSystem.linux, _openLinuxSqlite);
  });

  group('Phase 1: Drift SQLite + FTS5 & Strict Incognito Isolation', () {
    late KomaraDatabase db;

    setUp(() async {
      db = KomaraDatabase.inMemory();
      await db.ensureInitialized();
    });

    tearDown(() async {
      await db.close();
    });

    test('persists works, FTS5 searches titles/authors, and ships zero pre-installed repos', () async {
      final repos = await db.getRepoStores();
      expect(repos, isEmpty, reason: 'Clean Default State: zero pre-installed extension repos');

      final now = DateTime.now().millisecondsSinceEpoch;
      await db.upsertWork(
        WorkRecord(
          workKey: 'al:105398',
          title: 'Solo Leveling',
          altTitles: const ['Na Honjaman Level Up'],
          medium: WorkMedium.manhwa,
          author: 'Chugong',
          genres: const ['Action', 'Fantasy'],
          inShelf: true,
          addedAt: now,
          updatedAt: now,
        ),
      );
      await db.upsertUnits([
        UnitRecord(
          unitId: 'al:105398:1',
          workKey: 'al:105398',
          unitNum: 1,
          title: 'Prologue',
          url: 'https://example.com/1',
          uploadedAt: now,
          totalPages: 40,
        ),
      ]);

      final hits = await db.searchWorksFts('Chugong');
      expect(hits.length, 1);
      expect(hits.first.workKey, 'al:105398');

      // Normal mode writes history
      await db.recordReadingProgress(
        workKey: 'al:105398',
        unitId: 'al:105398:1',
        pageIndex: 12,
        totalPages: 40,
        markRead: false,
        incognito: false,
      );
      expect((await db.getHistory()).length, 1);

      // Clear and verify Incognito Mode writes ZERO rows to reading_history
      await db.clearAllHistory();
      await db.recordReadingProgress(
        workKey: 'al:105398',
        unitId: 'al:105398:1',
        pageIndex: 25,
        totalPages: 40,
        markRead: true,
        incognito: true,
      );
      expect(await db.getHistory(), isEmpty);
      final u = await db.getUnit('al:105398:1');
      expect(u?.isRead, isFalse, reason: 'Incognito must not mutate unit read status');
    });
  });

  group('Phase 1: Local CBZ Vault, ComicInfo.xml, .nomedia & Repo Index Parsers', () {
    test('SafLocalSource parses CBZ + ComicInfo.xml, creates .nomedia, and blocks Zip Slip', () async {
      final tmpDir = await Directory.systemTemp.createTemp('komara_vault_test_');
      addTearDown(() => tmpDir.delete(recursive: true));

      final archive = Archive();
      const comicXml = '''
        <ComicInfo>
          <Series>Editorial Chronicles</Series>
          <Title>Chapter 1: Ink &amp; Paper</Title>
          <Number>1</Number>
          <Writer>A. Inksmith</Writer>
          <Genre>Drama, Seinen</Genre>
        </ComicInfo>
      ''';
      final xmlBytes = utf8.encode(comicXml);
      archive.addFile(ArchiveFile('ComicInfo.xml', xmlBytes.length, xmlBytes));
      final fakePng = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      archive.addFile(ArchiveFile('001.png', fakePng.length, fakePng));
      archive.addFile(ArchiveFile('002.png', fakePng.length, fakePng));
      // Malicious Zip Slip path must be rejected
      archive.addFile(ArchiveFile('../escape.png', fakePng.length, fakePng));

      final cbzPath = p.join(tmpDir.path, 'editorial_01.cbz');
      await File(cbzPath).writeAsBytes(ZipEncoder().encode(archive));

      final local = SafLocalSource();
      await local.setVaultDirectory(tmpDir);
      expect(await File(p.join(tmpDir.path, '.nomedia')).exists(), isTrue);

      final popular = await local.getPopular(1);
      expect(popular.items.length, 1);

      final detail = await local.getWorkDetail(cbzPath);
      expect(detail.title, 'Editorial Chronicles');
      expect(detail.author, 'A. Inksmith');
      expect(detail.genres, containsAll(['Drama', 'Seinen']));

      final pages = await local.getPageList(cbzPath);
      expect(pages.length, 2, reason: 'Zip Slip ../escape.png must be filtered out');
      expect(SafLocalSource.isSafeArchivePath('../evil.jpg'), isFalse);
      expect(SafLocalSource.isSafeArchivePath('ch1/001.jpg'), isTrue);
    });

    test('RepoIndexParser handles both Mangayomi index.json and Mihon index.min.json', () {
      const mihonJson =
          '[{"name":"Tachiyomi: Sample","pkg":"eu.kanade.tachiyomi.extension.en.sample","apk":"sample.apk","lang":"en","version":"1.4.2","nsfw":0}]';
      final mihonEntries = RepoIndexParser.parse('https://repo.example/index.min.json', mihonJson);
      expect(mihonEntries.length, 1);
      expect(mihonEntries.first.backend, 'aniyomi');
      expect(mihonEntries.first.name, 'Sample');

      const mangayomiJson =
          '[{"id":"my_1","name":"MangaSample","lang":"en","version":"0.2.0","sourceCodeUrl":"https://repo.example/s.js","itemType":0}]';
      final myEntries = RepoIndexParser.parse('https://repo.example/index.json', mangayomiJson);
      expect(myEntries.length, 1);
      expect(myEntries.first.backend, 'mangayomi');
    });
  });

  group('Phase 1: Dual-Engine Reader, Tap Zones, Tiling, Color Filters & WCAG AA', () {
    test('smart auto-detection picks Webtoon for tall strips, RTL for Manga, LTR for Comics', () {
      expect(
        KomaraReaderEngine.detectOptimalMode(
          medium: WorkMedium.manga,
          firstPages: const [PageDimensions(800, 2600), PageDimensions(800, 2800)],
        ),
        ReaderMode.webtoon,
      );
      expect(
        KomaraReaderEngine.detectOptimalMode(
          medium: WorkMedium.manga,
          firstPages: const [PageDimensions(900, 1300)],
        ),
        ReaderMode.rtl,
      );
      expect(
        KomaraReaderEngine.detectOptimalMode(
          medium: WorkMedium.westernComic,
          firstPages: const [PageDimensions(900, 1300)],
        ),
        ReaderMode.ltr,
      );
      // Persisted manual override always wins
      expect(
        KomaraReaderEngine.detectOptimalMode(
          medium: WorkMedium.manhwa,
          firstPages: const [PageDimensions(800, 2800)],
          manualOverride: ReaderMode.rtl,
        ),
        ReaderMode.rtl,
      );
    });

    test('tall >4096px Webtoon strips slice into <=2048px GPU tiles', () {
      final tiles = KomaraReaderEngine.computeTileBands(9000);
      expect(tiles.length, 5);
      expect(tiles.every((t) => t.heightPx <= 2048), isTrue);
      expect(tiles.fold<int>(0, (s, t) => s + t.heightPx), 9000);
    });

    test('tap zones, spread pairing, color filters, and WCAG AA clamping work accurately', () {
      expect(
        KomaraReaderEngine.resolveTapZone(
          nx: 0.5,
          ny: 0.5,
          preset: TapZonePreset.lShaped,
          isRtl: false,
        ),
        ReaderTapAction.toggleOverlay,
      );
      final spreads = KomaraReaderEngine.buildSpreadPairs(const [
        PageDimensions(800, 1200), // cover solo
        PageDimensions(800, 1200),
        PageDimensions(800, 1200),
        PageDimensions(2000, 1200), // wide spread solo
      ]);
      expect(spreads, [
        [0],
        [1, 2],
        [3],
      ]);

      final matrix = ReaderColorFilterBuilder.buildMatrix(
        const ReaderColorFilterState(enabled: true, warmAmber: 0.5, softwareDim: 0.3, eInkGrayscale: true),
      );
      expect(matrix.length, 20);

      final clamped = KomaraTheme.clampAccentForSurface(
        const Color(0xFF222222),
        KomaraColors.surfaceObsidian,
      );
      expect(KomaraTheme.contrastRatio(clamped, KomaraColors.surfaceObsidian), greaterThanOrEqualTo(4.5));
    });

    test('Download filename disambiguation produces unique hashes for duplicate titles', () {
      final a = DownloadQueueController.safeDisambiguatedFilename(
        unitId: 'work:ch1_scanA',
        chapterTitle: 'Chapter 1',
        asCbz: true,
      );
      final b = DownloadQueueController.safeDisambiguatedFilename(
        unitId: 'work:ch1_scanB',
        chapterTitle: 'Chapter 1',
        asCbz: true,
      );
      expect(a, isNot(equals(b)));
      expect(a.endsWith('.cbz'), isTrue);
    });
  });

  group('Phase 2: Rate-Limit 429 Backoff, Universal Importers & Lossless Backup Round-Trip', () {
    test('RateLimitInterceptor tracks headers and detects degraded 30 req/min AniList window', () {
      RateLimitSnapshot? latest;
      final interceptor = RateLimitInterceptor(
        sleep: (_) async {},
        onStatusUpdate: (s) => latest = s,
      );
      final req = RequestOptions(path: '/');
      interceptor.onResponse(
        Response(
          requestOptions: req,
          statusCode: 200,
          headers: Headers.fromMap({
            'x-ratelimit-limit': ['30'],
            'x-ratelimit-remaining': ['12'],
          }),
        ),
        ResponseInterceptorHandler(),
      );
      expect(latest?.limit, 30);
      expect(latest?.remaining, 12);
      expect(latest?.isDegraded, isTrue);
    });

    test('komara_backup.zip lossless export -> wipe -> restore round-trip passes 100%', () async {
      final db = KomaraDatabase.inMemory();
      await db.ensureInitialized();
      addTearDown(db.close);

      final now = DateTime.now().millisecondsSinceEpoch;
      await db.upsertWork(
        WorkRecord(
          workKey: 'al:999',
          title: 'Vagabond',
          author: 'Takehiko Inoue',
          inShelf: true,
          personalScore: 9.8,
          addedAt: now,
          updatedAt: now,
        ),
      );
      await db.upsertUnits([
        UnitRecord(
          unitId: 'al:999:ch1',
          workKey: 'al:999',
          unitNum: 1,
          title: 'Shinmen Takezo',
          url: 'https://example.org/1',
          uploadedAt: now,
          isRead: true,
          lastPageRead: 22,
          isBookmarked: true,
        ),
      ]);
      await db.upsertRepoStore(
        const RepoStoreRecord(
          repoUrl: 'https://example.org/index.json',
          name: 'Custom Repo',
          format: 'mangayomi',
        ),
      );

      final backup = KomaraBackupService(db);
      final zipBytes = await backup.exportKomaraZip();

      await db.wipeUserData();
      expect(await db.getAllWorks(), isEmpty);

      final report = await backup.restoreKomaraZip(zipBytes);
      expect(report.worksRestored, 1);
      expect(report.unitsRestored, 1);
      expect(report.reposRestored, 1);

      final restoredWork = await db.getWork('al:999');
      final restoredUnit = await db.getUnit('al:999:ch1');
      expect(restoredWork?.title, 'Vagabond');
      expect(restoredUnit?.isRead, isTrue);
      expect(restoredUnit?.isBookmarked, isTrue);
    });

    test('.tachibk Protobuf+GZIP round-trip and MAL XML / Kenmei CSV / LoCG CSV importers', () {
      final now = DateTime.now().millisecondsSinceEpoch;
      final bundle = TachibkBundle(
        works: [
          WorkRecord(
            workKey: 'al:1',
            title: 'Berserk',
            author: 'Kentaro Miura',
            inShelf: true,
            addedAt: now,
            updatedAt: now,
          ),
        ],
        units: [
          UnitRecord(
            unitId: 'al:1:1',
            workKey: 'al:1',
            unitNum: 1,
            title: 'The Black Swordsman',
            url: '/berserk/1',
            uploadedAt: now,
            isRead: true,
          ),
        ],
        categories: const [CategoryRecord(categoryId: 'fav', name: 'Favorites', sortOrder: 0)],
      );

      final encoded = TachibkCodec.encode(bundle);
      final decoded = TachibkCodec.decode(encoded);
      expect(decoded.works.single.title, 'Berserk');
      expect(decoded.units.single.isRead, isTrue);
      expect(decoded.categories.single.name, 'Favorites');

      const malXml =
          '<myanimelist><manga><manga_mangadb_id>2</manga_mangadb_id><manga_title>Monster</manga_title><my_score>10</my_score><my_status>Completed</my_status></manga></myanimelist>';
      expect(ExternalLibraryImporters.importMalXml(malXml).single.title, 'Monster');

      const kenmeiCsv = 'title,status,score\nOmniscient Reader,Reading,9.5\n';
      expect(ExternalLibraryImporters.importKenmeiCsv(kenmeiCsv).single.title, 'Omniscient Reader');

      const locgCsv = 'Series,Publisher\nSaga,Image Comics\n';
      final comic = ExternalLibraryImporters.importLeagueOfComicGeeksCsv(locgCsv).single;
      expect(comic.medium, WorkMedium.westernComic);
      expect(comic.author, 'Image Comics');
    });
  });

  group('Phase 3–5: Native Ed25519 Crypto, Taste Match, Reading DNA & Deep-Link Bus', () {
    test('Ed25519 signing verifies valid payloads, rejects forged ones, and AES-GCM recovery decrypts', () async {
      final signer = Ed25519Signer();
      final kp = await signer.generateAndStoreKeyPair();
      final payload = Ed25519Signer.commentPayload(
        handle: 'koma_fan',
        workKey: 'al:105398',
        unitNum: 142,
        body: 'Incredible double-page panel!',
        timestampSec: 1760000000,
      );
      final sig = await signer.signBytes(payload);
      expect(
        await signer.verifyBytes(
          publicKeyBase64: kp.publicKeyBase64,
          message: payload,
          signatureBase64: sig,
        ),
        isTrue,
      );
      expect(
        await signer.verifyBytes(
          publicKeyBase64: kp.publicKeyBase64,
          message: utf8.encode('tampered'),
          signatureBase64: sig,
        ),
        isFalse,
      );

      final blob = await signer.encryptRecoveryKey(passphrase: 'editorial-ink-2026', iterations: 5000);
      final restored = await signer.decryptRecoveryKey(blob: blob, passphrase: 'editorial-ink-2026');
      final restoredPub = await restored.extractPublicKey();
      expect(base64Encode(restoredPub.bytes), kp.publicKeyBase64);
    });

    test('TasteMatchEngine computes cosine compatibility offline and DeepLinkBus routes komara://', () {
      final match = TasteMatchEngine.compute(
        const {'al:1': 10, 'al:2': 9, 'al:3': 8},
        const {'al:1': 10, 'al:2': 9, 'al:3': 8},
      );
      expect(match.compatibilityPercent, 100);
      expect(match.sharedTopWorks.first, 'al:1');

      expect(KomaraDeepLinkBus.resolveRoute(Uri.parse('komara://work/al:105398')), '/work/al%3A105398');
      expect(KomaraDeepLinkBus.resolveRoute(Uri.parse('komara://stack/s42')), '/stack/s42');
      expect(KomaraDeepLinkBus.resolveRoute(Uri.parse('komara://profile/koma_fan')), '/profile/koma_fan');
      expect(KomaraDeepLinkBus.resolveRoute(Uri.parse('komara://add-repo?url=https://x')), '/browse');
    });
  });

  testWidgets('First-run Onboarding launches cleanly and transitions to strict 4-tab NavigationBar',
      (tester) async {
    final db = KomaraDatabase.inMemory();
    await db.ensureInitialized();
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const KomaraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // First-run boots into Editorial Ink Onboarding
    expect(find.text('Skip'), findsOneWidget);
    expect(find.text('Continue'), findsOneWidget);

    // Advance one stage to live canvas previews, then skip cleanly into Home
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Choose your reading canvas'), findsOneWidget);

    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();

    expect(find.byType(NavigationDestination), findsNWidgets(4));
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Shelf'), findsOneWidget);
    expect(find.text('Browse'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
  });

  test('KomaraReleaseChannel parses alpha, beta, stable with alpha fallback', () {
    expect(KomaraReleaseChannel.parse('alpha'), KomaraReleaseChannel.alpha);
    expect(KomaraReleaseChannel.parse('BETA'), KomaraReleaseChannel.beta);
    expect(KomaraReleaseChannel.parse(' stable '), KomaraReleaseChannel.stable);
    expect(KomaraReleaseChannel.parse('unknown'), KomaraReleaseChannel.alpha);
    expect(KomaraReleaseChannel.alpha.displayName, 'Alpha');
    expect(KomaraReleaseChannel.beta.displayName, 'Beta');
    expect(KomaraReleaseChannel.stable.displayName, 'Stable');
  });
}
