import 'package:flutter_test/flutter_test.dart';
import 'package:komico/modules/fetcher/clips_fetcher.dart';
import 'package:komico/modules/fetcher/mangayomi_runners.dart';
import 'package:komico/modules/manager/cloud_sync_service.dart';
import 'package:komico/modules/manager/deduplicator.dart';
import 'package:komico/modules/manager/manager_providers.dart';
import 'package:komico/modules/manager/models.dart';
import 'package:komico/modules/manager/passkey_service.dart';

void main() {
  group('SeriesDeduplicator', () {
    test('normalizes release tags, brackets, and punctuation', () {
      expect(
        SeriesDeduplicator.normalizeTitle('Solo Leveling (Official) [Full Color] — Manhwa'),
        'solo leveling',
      );
      expect(
        SeriesDeduplicator.normalizeTitle('One Piece (Digital Manga)'),
        'one piece',
      );
    });

    test('computes Jaro-Winkler similarity >= 0.88 for close titles and groups them', () {
      final dedup = SeriesDeduplicator();
      final groups = dedup.deduplicate(const [
        SeriesCandidate(
          sourceId: 'src_a',
          sourceName: 'Source A',
          seriesUrl: 'https://a.example/solo',
          title: 'Solo Leveling (Official)',
          format: ContentFormat.manhwa,
          coverUrl: 'https://img.example/cover.jpg',
        ),
        SeriesCandidate(
          sourceId: 'src_b',
          sourceName: 'Source B',
          seriesUrl: 'https://b.example/solo-leveling',
          title: 'Solo Leveling [Color]',
          format: ContentFormat.manhwa,
          description: 'Arise.',
        ),
        SeriesCandidate(
          sourceId: 'src_a',
          sourceName: 'Source A',
          seriesUrl: 'https://a.example/vagabond',
          title: 'Vagabond',
          format: ContentFormat.manga,
        ),
      ]);

      expect(groups.length, 2);
      final solo = groups.firstWhere((g) => g.normalizedTitle == 'solo leveling');
      expect(solo.sources.length, 2);
      expect(solo.coverUrl, 'https://img.example/cover.jpg');
      expect(solo.description, 'Arise.');
    });
  });

  group('ClipsFetcher title extraction & filtering', () {
    test('matches promo keywords and extracts clean series title', () {
      expect(ClipsFetcher.matchesPromoFilter('Omniscient Reader | Official Trailer #shorts'), isTrue);
      expect(
        ClipsFetcher.extractSeriesTitle('Omniscient Reader | Official Trailer #shorts [WEBTOON]'),
        'Omniscient Reader',
      );
    });
  });

  group('Zero-backend cloud sync merge (Last-Write-Wins)', () {
    test('merges library entries and reading history using updatedAt timestamps', () {
      final older = DateTime.utc(2026, 1, 1);
      final newer = DateTime.utc(2026, 2, 1);

      final localLib = LibraryPayload(
        shelves: LibraryPayload.defaultShelves,
        entries: [
          LibraryEntry(
            canonicalId: 'k_1',
            sourceId: 'src_a',
            seriesUrl: '/s/1',
            title: 'Tower of God',
            shelf: 'Completed',
            addedAt: older,
            updatedAt: newer,
          ),
        ],
        updatedAt: newer,
      );
      final remoteLib = LibraryPayload(
        shelves: LibraryPayload.defaultShelves,
        entries: [
          LibraryEntry(
            canonicalId: 'k_1',
            sourceId: 'src_a',
            seriesUrl: '/s/1',
            title: 'Tower of God',
            shelf: 'Reading',
            addedAt: older,
            updatedAt: older,
          ),
        ],
        updatedAt: older,
      );

      final merged = KomicoAuthAndSyncService.mergeLibraries(localLib, remoteLib);
      expect(merged.entries.single.shelf, 'Completed');
    });
  });

  group('Android-encrypted local Access Password', () {
    test('generates local kmc- access password and enc_ credential ID without external passkey calls', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final service = PasskeyAndRegistryService(
        buildConfig: KomicoBuildConfig.fromEnvironment(),
      );
      final result = await service.createAndRegisterPasskey(
        username: 'komico_reader',
        nickname: 'Reader',
      );
      expect(result.credentialId, startsWith('enc_'));
      expect(result.accessPassword, isNotNull);
      expect(result.accessPassword!, startsWith('kmc-'));
      expect(result.accessPassword!.split('-').length, 6);
    });
  });

  group('Regression fixes', () {
    test('naturalCompareStrings orders numbered archive pages and chapters numerically', () {
      final pages = ['page10.jpg', 'page2.jpg', 'page1.jpg', 'page20.jpg', 'page3.jpg']
        ..sort(naturalCompareStrings);
      expect(pages, ['page1.jpg', 'page2.jpg', 'page3.jpg', 'page10.jpg', 'page20.jpg']);
    });

    test('deterministicDownloadId produces stable cross-run SHA-1 IDs', () {
      final id1 = KomicoManagerNotifier.deterministicDownloadId('src_a', '/ch/1');
      final id2 = KomicoManagerNotifier.deterministicDownloadId('src_a', '/ch/1');
      final id3 = KomicoManagerNotifier.deterministicDownloadId('src_a', '/ch/2');
      expect(id1, id2);
      expect(id1, isNot(id3));
      expect(id1.length, 24);
    });
  });
}
