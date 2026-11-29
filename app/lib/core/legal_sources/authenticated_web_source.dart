import '../extensions/content_source.dart';
import 'secure_cookie_vault.dart';

class LegalProviderSpec {
  final String id;
  final String name;
  final String baseUrl;
  final String loginUrl;
  final String mediumHint;
  final bool supportsInAppWebView;

  const LegalProviderSpec({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.loginUrl,
    required this.mediumHint,
    this.supportsInAppWebView = true,
  });
}

/// Official legal platforms & DRM deep-link directory (Section 5.3).
abstract final class LegalProviders {
  static const List<LegalProviderSpec> launchAdapters = [
    LegalProviderSpec(
      id: 'legal_webtoon',
      name: 'WEBTOON',
      baseUrl: 'https://www.webtoons.com',
      loginUrl: 'https://www.webtoons.com/member/login',
      mediumHint: 'Webtoon',
    ),
    LegalProviderSpec(
      id: 'legal_mangaplus',
      name: 'MANGA Plus by SHUEISHA',
      baseUrl: 'https://mangaplus.shueisha.co.jp',
      loginUrl: 'https://mangaplus.shueisha.co.jp/updates',
      mediumHint: 'Manga',
    ),
    LegalProviderSpec(
      id: 'legal_viz',
      name: 'VIZ / Shonen Jump',
      baseUrl: 'https://www.viz.com/shonenjump',
      loginUrl: 'https://www.viz.com/account/login',
      mediumHint: 'Manga',
    ),
    LegalProviderSpec(
      id: 'legal_tapas',
      name: 'Tapas',
      baseUrl: 'https://tapas.io',
      loginUrl: 'https://tapas.io/account/signin',
      mediumHint: 'Manhwa',
    ),
    LegalProviderSpec(
      id: 'legal_globalcomix',
      name: 'GlobalComix',
      baseUrl: 'https://globalcomix.com',
      loginUrl: 'https://globalcomix.com/login',
      mediumHint: 'Comic',
    ),
  ];

  static const List<LegalProviderSpec> officialDeepLinks = [
    LegalProviderSpec(
      id: 'deep_marvel_unlimited',
      name: 'Marvel Unlimited',
      baseUrl: 'https://www.marvel.com/unlimited',
      loginUrl: 'https://www.marvel.com/unlimited',
      mediumHint: 'Comic',
      supportsInAppWebView: false,
    ),
    LegalProviderSpec(
      id: 'deep_kindle_comixology',
      name: 'Kindle / ComiXology',
      baseUrl: 'https://www.amazon.com/kindle-dbs/comics-store/home',
      loginUrl: 'https://www.amazon.com/kindle-dbs/comics-store/home',
      mediumHint: 'Comic',
      supportsInAppWebView: false,
    ),
  ];

  static List<Map<String, String>> whereToReadLinks(String title) {
    final q = Uri.encodeQueryComponent(title);
    return [
      {'name': 'WEBTOON', 'url': 'https://www.webtoons.com/en/search?keyword=$q'},
      {'name': 'MANGA Plus', 'url': 'https://mangaplus.shueisha.co.jp/search_result?keyword=$q'},
      {'name': 'VIZ Media', 'url': 'https://www.viz.com/search?search=$q'},
      {'name': 'Tapas', 'url': 'https://tapas.io/search?q=$q'},
      {'name': 'GlobalComix', 'url': 'https://globalcomix.com/search?q=$q'},
      {'name': 'Marvel Unlimited', 'url': 'https://www.marvel.com/search?limit=20&query=$q'},
      {'name': 'Kindle / ComiXology', 'url': 'https://www.amazon.com/s?k=$q&i=comics-manga'},
    ];
  }
}

/// Authenticated legal WebView source backed by [SecureCookieVault].
class AuthenticatedWebSource implements ContentSource {
  final LegalProviderSpec spec;
  final SecureCookieVault cookieVault;
  Map<String, String> _cachedCookies = const {};

  AuthenticatedWebSource({
    required this.spec,
    required this.cookieVault,
  });

  @override
  String get id => spec.id;

  @override
  String get name => spec.name;

  @override
  String get lang => 'en';

  @override
  SourceOrigin get origin => SourceOrigin.legalWeb;

  @override
  bool get supportsLatest => true;

  @override
  bool get isNsfw => false;

  Future<void> refreshSessionCache() async {
    _cachedCookies = await cookieVault.loadCookies(id);
  }

  @override
  Future<WorkPage> getPopular(int page) async {
    await refreshSessionCache();
    return const WorkPage(items: [], hasNextPage: false);
  }

  @override
  Future<WorkPage> getLatestUpdates(int page) async {
    await refreshSessionCache();
    return const WorkPage(items: [], hasNextPage: false);
  }

  @override
  Future<WorkPage> search(String query, int page, List<SourceFilter> filters) async {
    await refreshSessionCache();
    return const WorkPage(items: [], hasNextPage: false);
  }

  @override
  Future<WorkDetail> getWorkDetail(String workUrl) async {
    return WorkDetail(title: spec.name, url: workUrl);
  }

  @override
  Future<List<UnitItem>> getUnitList(String workUrl) async => const [];

  @override
  Future<List<ReaderPage>> getPageList(String unitUrl) async => const [];

  @override
  Map<String, String> getImageHeaders(String imageUrl) {
    final cookieHeader = _cachedCookies.entries.map((e) => '${e.key}=${e.value}').join('; ');
    return {
      'Referer': spec.baseUrl,
      'User-Agent': 'Mozilla/5.0 (Android 14; Mobile) AppleWebKit/537.36 Komara/1.0',
      if (cookieHeader.isNotEmpty) 'Cookie': cookieHeader,
    };
  }
}
