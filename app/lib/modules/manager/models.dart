import 'dart:convert';

enum BuildFlavor { release, beta, debug }

enum ReleaseChannel { alpha, beta, stable }

class KomicoBuildConfig {
  const KomicoBuildConfig({
    required this.flavor,
    required this.channel,
    required this.versionName,
    required this.versionCode,
    required this.serviceBaseUrl,
    required this.githubClientId,
    this.googleClientId = '',
    required this.sentryDsn,
  });

  final BuildFlavor flavor;
  final ReleaseChannel channel;
  final String versionName;
  final int versionCode;
  final String serviceBaseUrl;
  final String githubClientId;
  final String googleClientId;
  final String sentryDsn;

  bool get isDeveloperEnabled => flavor == BuildFlavor.beta || flavor == BuildFlavor.debug;

  factory KomicoBuildConfig.fromEnvironment() {
    const rawFlavor = String.fromEnvironment('KOMICO_FLAVOR', defaultValue: 'debug');
    const rawChannel = String.fromEnvironment('KOMICO_CHANNEL', defaultValue: 'alpha');
    const versionName = String.fromEnvironment('KOMICO_VERSION_NAME', defaultValue: '1.0.0');
    const versionCode = int.fromEnvironment('KOMICO_VERSION_CODE', defaultValue: 10000);
    const serviceBaseUrl = String.fromEnvironment(
      'KOMICO_SERVICE_URL',
      defaultValue: 'https://api.komico.app',
    );
    const githubClientId = String.fromEnvironment('KOMICO_GITHUB_CLIENT_ID', defaultValue: '');
    const googleClientId = String.fromEnvironment('KOMICO_GOOGLE_CLIENT_ID', defaultValue: '');
    const sentryDsn = String.fromEnvironment('KOMICO_SENTRY_DSN', defaultValue: '');

    final flavor = switch (rawFlavor.toLowerCase()) {
      'release' => BuildFlavor.release,
      'beta' => BuildFlavor.beta,
      _ => BuildFlavor.debug,
    };

    final channel = switch (rawChannel.toLowerCase()) {
      'stable' => ReleaseChannel.stable,
      'beta' => ReleaseChannel.beta,
      _ => ReleaseChannel.alpha,
    };

    return KomicoBuildConfig(
      flavor: flavor,
      channel: channel,
      versionName: versionName,
      versionCode: versionCode,
      serviceBaseUrl: serviceBaseUrl,
      githubClientId: githubClientId,
      googleClientId: googleClientId,
      sentryDsn: sentryDsn,
    );
  }
}

enum AuthProviderType { none, google, github, guest }

enum ContentFormat { webtoon, manhwa, manhua, manga, comic }

extension ContentFormatExt on ContentFormat {
  String get key => name;

  String get displayName => switch (this) {
        ContentFormat.webtoon => 'Webtoons',
        ContentFormat.manhwa => 'Manhwa',
        ContentFormat.manhua => 'Manhua',
        ContentFormat.manga => 'Manga',
        ContentFormat.comic => 'Comics',
      };

  static ContentFormat fromString(String? raw) {
    final lower = (raw ?? '').toLowerCase().trim();
    if (lower.contains('webtoon') || lower.contains('long strip')) return ContentFormat.webtoon;
    if (lower.contains('manhwa') || lower.contains('korean')) return ContentFormat.manhwa;
    if (lower.contains('manhua') || lower.contains('chinese')) return ContentFormat.manhua;
    if (lower.contains('comic') || lower.contains('western')) return ContentFormat.comic;
    return ContentFormat.manga;
  }
}

enum FormatPreference { like, neutral, dislike }

extension FormatPreferenceExt on FormatPreference {
  FormatPreference next() => switch (this) {
        FormatPreference.like => FormatPreference.neutral,
        FormatPreference.neutral => FormatPreference.dislike,
        FormatPreference.dislike => FormatPreference.like,
      };

  static FormatPreference fromString(String? raw) => switch ((raw ?? '').toLowerCase()) {
        'like' => FormatPreference.like,
        'dislike' => FormatPreference.dislike,
        _ => FormatPreference.neutral,
      };
}

enum ReadingLayout { verticalScroll, rightToLeft, leftToRight, doublePageSpread }

extension ReadingLayoutExt on ReadingLayout {
  String get label => switch (this) {
        ReadingLayout.verticalScroll => 'Vertical Scroll',
        ReadingLayout.rightToLeft => 'Right to Left',
        ReadingLayout.leftToRight => 'Left to Right',
        ReadingLayout.doublePageSpread => 'Double Page',
      };

  static ReadingLayout fromString(String? raw) =>
      ReadingLayout.values.firstWhere((e) => e.name == raw, orElse: () => ReadingLayout.verticalScroll);
}

enum UpscalerQuality { off, balanced, high }

extension UpscalerQualityExt on UpscalerQuality {
  String get label => switch (this) {
        UpscalerQuality.off => 'Off',
        UpscalerQuality.balanced => 'Balanced',
        UpscalerQuality.high => 'High',
      };

  double get shaderStrength => switch (this) {
        UpscalerQuality.off => 0.0,
        UpscalerQuality.balanced => 0.45,
        UpscalerQuality.high => 0.90,
      };

  static UpscalerQuality fromString(String? raw) =>
      UpscalerQuality.values.firstWhere((e) => e.name == raw, orElse: () => UpscalerQuality.balanced);
}

enum TapZonePreset { standard, kindle, edgeOnly, disabled }

extension TapZonePresetExt on TapZonePreset {
  String get label => switch (this) {
        TapZonePreset.standard => '3x3 Standard',
        TapZonePreset.kindle => 'Kindle',
        TapZonePreset.edgeOnly => 'Edges Only',
        TapZonePreset.disabled => 'Disabled',
      };

  static TapZonePreset fromString(String? raw) =>
      TapZonePreset.values.firstWhere((e) => e.name == raw, orElse: () => TapZonePreset.standard);
}

/// Cloud Schema 1: `profile.json`
class UserProfile {
  const UserProfile({
    required this.username,
    required this.nickname,
    this.avatarBase64,
    required this.passkeyCredentialId,
    required this.createdAt,
  });

  final String username;
  final String nickname;
  final String? avatarBase64;
  final String passkeyCredentialId;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => {
        'username': username,
        'nickname': nickname,
        'avatarBase64': avatarBase64,
        'passkeyCredentialId': passkeyCredentialId,
        'createdAt': createdAt.toUtc().toIso8601String(),
      };

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
        username: (json['username'] ?? '').toString(),
        nickname: (json['nickname'] ?? 'Reader').toString(),
        avatarBase64: json['avatarBase64'] as String?,
        passkeyCredentialId: (json['passkeyCredentialId'] ?? '').toString(),
        createdAt: DateTime.tryParse((json['createdAt'] ?? '').toString()) ?? DateTime.now().toUtc(),
      );

  UserProfile copyWith({
    String? username,
    String? nickname,
    String? avatarBase64,
    String? passkeyCredentialId,
    DateTime? createdAt,
  }) =>
      UserProfile(
        username: username ?? this.username,
        nickname: nickname ?? this.nickname,
        avatarBase64: avatarBase64 ?? this.avatarBase64,
        passkeyCredentialId: passkeyCredentialId ?? this.passkeyCredentialId,
        createdAt: createdAt ?? this.createdAt,
      );
}

class ReaderDefaults {
  const ReaderDefaults({
    this.layout = ReadingLayout.verticalScroll,
    this.upscaler = UpscalerQuality.balanced,
    this.tapZones = TapZonePreset.standard,
    this.preloadChapters = 3,
    this.volumeKeysEnabled = true,
    this.autoCropBorders = true,
    this.warmNightFilter = 0.0,
    this.brightnessOverride,
    this.autoScrollSpeed = 1.0,
  });

  final ReadingLayout layout;
  final UpscalerQuality upscaler;
  final TapZonePreset tapZones;
  final int preloadChapters;
  final bool volumeKeysEnabled;
  final bool autoCropBorders;
  final double warmNightFilter;
  final double? brightnessOverride;
  final double autoScrollSpeed;

  Map<String, dynamic> toJson() => {
        'layout': layout.name,
        'upscaler': upscaler.name,
        'tapZones': tapZones.name,
        'preloadChapters': preloadChapters,
        'volumeKeysEnabled': volumeKeysEnabled,
        'autoCropBorders': autoCropBorders,
        'warmNightFilter': warmNightFilter,
        'brightnessOverride': brightnessOverride,
        'autoScrollSpeed': autoScrollSpeed,
      };

  factory ReaderDefaults.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const ReaderDefaults();
    return ReaderDefaults(
      layout: ReadingLayoutExt.fromString(json['layout'] as String?),
      upscaler: UpscalerQualityExt.fromString(json['upscaler'] as String?),
      tapZones: TapZonePresetExt.fromString(json['tapZones'] as String?),
      preloadChapters: ((json['preloadChapters'] as num?)?.toInt() ?? 3).clamp(1, 5),
      volumeKeysEnabled: json['volumeKeysEnabled'] as bool? ?? true,
      autoCropBorders: json['autoCropBorders'] as bool? ?? true,
      warmNightFilter: ((json['warmNightFilter'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 1.0),
      brightnessOverride: (json['brightnessOverride'] as num?)?.toDouble(),
      autoScrollSpeed: ((json['autoScrollSpeed'] as num?)?.toDouble() ?? 1.0).clamp(0.25, 3.0),
    );
  }

  ReaderDefaults copyWith({
    ReadingLayout? layout,
    UpscalerQuality? upscaler,
    TapZonePreset? tapZones,
    int? preloadChapters,
    bool? volumeKeysEnabled,
    bool? autoCropBorders,
    double? warmNightFilter,
    double? brightnessOverride,
    bool clearBrightness = false,
    double? autoScrollSpeed,
  }) =>
      ReaderDefaults(
        layout: layout ?? this.layout,
        upscaler: upscaler ?? this.upscaler,
        tapZones: tapZones ?? this.tapZones,
        preloadChapters: preloadChapters ?? this.preloadChapters,
        volumeKeysEnabled: volumeKeysEnabled ?? this.volumeKeysEnabled,
        autoCropBorders: autoCropBorders ?? this.autoCropBorders,
        warmNightFilter: warmNightFilter ?? this.warmNightFilter,
        brightnessOverride: clearBrightness ? null : (brightnessOverride ?? this.brightnessOverride),
        autoScrollSpeed: autoScrollSpeed ?? this.autoScrollSpeed,
      );
}

/// Cloud Schema 2: `preferences.json`
class UserPreferences {
  const UserPreferences({
    required this.formats,
    this.uiScale = 1.05,
    this.readerDefaults = const ReaderDefaults(),
    this.accentColorValue = 0xFF3869F4,
    this.glassBlurSigma = 16.0,
    this.showContinueReading = true,
    this.showLibraryOnHome = true,
    this.showRecommendations = true,
    this.showPopular = true,
    this.wifiOnlyDownloads = true,
    this.autoDeleteReadChapters = false,
    this.downloadConcurrency = 3,
    this.maxStorageMb = 4096,
    this.crashDiagnosticsEnabled = false,
    required this.updatedAt,
  });

  final Map<ContentFormat, FormatPreference> formats;
  final double uiScale;
  final ReaderDefaults readerDefaults;
  final int accentColorValue;
  final double glassBlurSigma;
  final bool showContinueReading;
  final bool showLibraryOnHome;
  final bool showRecommendations;
  final bool showPopular;
  final bool wifiOnlyDownloads;
  final bool autoDeleteReadChapters;
  final int downloadConcurrency;
  final int maxStorageMb;
  final bool crashDiagnosticsEnabled;
  final DateTime updatedAt;

  factory UserPreferences.initial() => UserPreferences(
        formats: const {
          ContentFormat.webtoon: FormatPreference.like,
          ContentFormat.manhwa: FormatPreference.like,
          ContentFormat.manhua: FormatPreference.neutral,
          ContentFormat.manga: FormatPreference.like,
          ContentFormat.comic: FormatPreference.neutral,
        },
        uiScale: 1.05,
        updatedAt: DateTime.now().toUtc(),
      );

  Map<String, dynamic> toJson() => {
        'formats': {
          for (final entry in formats.entries) entry.key.key: entry.value.name,
        },
        'uiScale': uiScale,
        'readerDefaults': readerDefaults.toJson(),
        'accentColorValue': accentColorValue,
        'glassBlurSigma': glassBlurSigma,
        'homeSections': {
          'continueReading': showContinueReading,
          'library': showLibraryOnHome,
          'recommendations': showRecommendations,
          'popular': showPopular,
        },
        'downloads': {
          'wifiOnly': wifiOnlyDownloads,
          'autoDeleteRead': autoDeleteReadChapters,
          'concurrency': downloadConcurrency,
          'maxStorageMb': maxStorageMb,
        },
        'crashDiagnosticsEnabled': crashDiagnosticsEnabled,
        'updatedAt': updatedAt.toUtc().toIso8601String(),
      };

  factory UserPreferences.fromJson(Map<String, dynamic> json) {
    final rawFormats = (json['formats'] as Map<String, dynamic>?) ?? {};
    final parsedFormats = <ContentFormat, FormatPreference>{
      for (final fmt in ContentFormat.values)
        fmt: FormatPreferenceExt.fromString(rawFormats[fmt.key] as String?),
    };
    final homeSections = (json['homeSections'] as Map<String, dynamic>?) ?? {};
    final downloads = (json['downloads'] as Map<String, dynamic>?) ?? {};

    return UserPreferences(
      formats: parsedFormats,
      uiScale: ((json['uiScale'] as num?)?.toDouble() ?? 1.05).clamp(0.85, 1.35),
      readerDefaults: ReaderDefaults.fromJson(json['readerDefaults'] as Map<String, dynamic>?),
      accentColorValue: (json['accentColorValue'] as num?)?.toInt() ?? 0xFF3869F4,
      glassBlurSigma: ((json['glassBlurSigma'] as num?)?.toDouble() ?? 16.0).clamp(4.0, 28.0),
      showContinueReading: homeSections['continueReading'] as bool? ?? true,
      showLibraryOnHome: homeSections['library'] as bool? ?? true,
      showRecommendations: homeSections['recommendations'] as bool? ?? true,
      showPopular: homeSections['popular'] as bool? ?? true,
      wifiOnlyDownloads: downloads['wifiOnly'] as bool? ?? true,
      autoDeleteReadChapters: downloads['autoDeleteRead'] as bool? ?? false,
      downloadConcurrency: ((downloads['concurrency'] as num?)?.toInt() ?? 3).clamp(1, 6),
      maxStorageMb: ((downloads['maxStorageMb'] as num?)?.toInt() ?? 4096).clamp(512, 65536),
      crashDiagnosticsEnabled: json['crashDiagnosticsEnabled'] as bool? ?? false,
      updatedAt: DateTime.tryParse((json['updatedAt'] ?? '').toString()) ?? DateTime.now().toUtc(),
    );
  }

  UserPreferences copyWith({
    Map<ContentFormat, FormatPreference>? formats,
    double? uiScale,
    ReaderDefaults? readerDefaults,
    int? accentColorValue,
    double? glassBlurSigma,
    bool? showContinueReading,
    bool? showLibraryOnHome,
    bool? showRecommendations,
    bool? showPopular,
    bool? wifiOnlyDownloads,
    bool? autoDeleteReadChapters,
    int? downloadConcurrency,
    int? maxStorageMb,
    bool? crashDiagnosticsEnabled,
    DateTime? updatedAt,
  }) =>
      UserPreferences(
        formats: formats ?? this.formats,
        uiScale: (uiScale ?? this.uiScale).clamp(0.85, 1.35),
        readerDefaults: readerDefaults ?? this.readerDefaults,
        accentColorValue: accentColorValue ?? this.accentColorValue,
        glassBlurSigma: glassBlurSigma ?? this.glassBlurSigma,
        showContinueReading: showContinueReading ?? this.showContinueReading,
        showLibraryOnHome: showLibraryOnHome ?? this.showLibraryOnHome,
        showRecommendations: showRecommendations ?? this.showRecommendations,
        showPopular: showPopular ?? this.showPopular,
        wifiOnlyDownloads: wifiOnlyDownloads ?? this.wifiOnlyDownloads,
        autoDeleteReadChapters: autoDeleteReadChapters ?? this.autoDeleteReadChapters,
        downloadConcurrency: downloadConcurrency ?? this.downloadConcurrency,
        maxStorageMb: maxStorageMb ?? this.maxStorageMb,
        crashDiagnosticsEnabled: crashDiagnosticsEnabled ?? this.crashDiagnosticsEnabled,
        updatedAt: updatedAt ?? DateTime.now().toUtc(),
      );
}

/// Cloud Schema 3: `library.json` entry
class LibraryEntry {
  const LibraryEntry({
    required this.canonicalId,
    required this.sourceId,
    required this.seriesUrl,
    required this.title,
    required this.shelf,
    required this.addedAt,
    this.coverUrl,
    this.format = ContentFormat.manga,
    this.isDownloaded = false,
    this.upscalerOverride,
    this.updatedAt,
  });

  final String canonicalId;
  final String sourceId;
  final String seriesUrl;
  final String title;
  final String shelf;
  final DateTime addedAt;
  final String? coverUrl;
  final ContentFormat format;
  final bool isDownloaded;
  final UpscalerQuality? upscalerOverride;
  final DateTime? updatedAt;

  Map<String, dynamic> toJson() => {
        'canonicalId': canonicalId,
        'sourceId': sourceId,
        'seriesUrl': seriesUrl,
        'title': title,
        'shelf': shelf,
        'addedAt': addedAt.toUtc().toIso8601String(),
        if (coverUrl != null) 'coverUrl': coverUrl,
        'format': format.key,
        'isDownloaded': isDownloaded,
        if (upscalerOverride != null) 'upscalerOverride': upscalerOverride!.name,
        'updatedAt': (updatedAt ?? addedAt).toUtc().toIso8601String(),
      };

  factory LibraryEntry.fromJson(Map<String, dynamic> json) => LibraryEntry(
        canonicalId: (json['canonicalId'] ?? '').toString(),
        sourceId: (json['sourceId'] ?? '').toString(),
        seriesUrl: (json['seriesUrl'] ?? '').toString(),
        title: (json['title'] ?? '').toString(),
        shelf: (json['shelf'] ?? 'Reading').toString(),
        addedAt: DateTime.tryParse((json['addedAt'] ?? '').toString()) ?? DateTime.now().toUtc(),
        coverUrl: json['coverUrl'] as String?,
        format: ContentFormatExt.fromString(json['format'] as String?),
        isDownloaded: json['isDownloaded'] as bool? ?? false,
        upscalerOverride: json['upscalerOverride'] != null
            ? UpscalerQualityExt.fromString(json['upscalerOverride'] as String?)
            : null,
        updatedAt: DateTime.tryParse((json['updatedAt'] ?? '').toString()),
      );
}

class LibraryPayload {
  const LibraryPayload({
    required this.shelves,
    required this.entries,
    required this.updatedAt,
  });

  final List<String> shelves;
  final List<LibraryEntry> entries;
  final DateTime updatedAt;

  static const defaultShelves = ['Reading', 'Completed', 'Plan to Read'];

  Map<String, dynamic> toJson() => {
        'shelves': shelves,
        'entries': entries.map((e) => e.toJson()).toList(),
        'updatedAt': updatedAt.toUtc().toIso8601String(),
      };

  factory LibraryPayload.fromJson(Map<String, dynamic> json) => LibraryPayload(
        shelves: ((json['shelves'] as List<dynamic>?) ?? defaultShelves).map((e) => e.toString()).toList(),
        entries: ((json['entries'] as List<dynamic>?) ?? [])
            .whereType<Map<String, dynamic>>()
            .map(LibraryEntry.fromJson)
            .toList(),
        updatedAt: DateTime.tryParse((json['updatedAt'] ?? '').toString()) ?? DateTime.now().toUtc(),
      );
}

/// Cloud Schema 4: `history.json` item
class HistoryItem {
  const HistoryItem({
    required this.canonicalId,
    required this.sourceId,
    required this.chapterUrl,
    required this.chapterNumber,
    required this.pageIndex,
    required this.updatedAt,
    this.totalPages = 1,
    this.seriesTitle = '',
    this.seriesUrl = '',
    this.chapterTitle = '',
    this.coverUrl,
  });

  final String canonicalId;
  final String sourceId;
  final String chapterUrl;
  final double chapterNumber;
  final int pageIndex;
  final DateTime updatedAt;
  final int totalPages;
  final String seriesTitle;
  final String seriesUrl;
  final String chapterTitle;
  final String? coverUrl;

  double get progress => totalPages > 0 ? ((pageIndex + 1) / totalPages).clamp(0.0, 1.0) : 0.0;

  Map<String, dynamic> toJson() => {
        'canonicalId': canonicalId,
        'sourceId': sourceId,
        'chapterUrl': chapterUrl,
        'chapterNumber': chapterNumber,
        'pageIndex': pageIndex,
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        'totalPages': totalPages,
        'seriesTitle': seriesTitle,
        'seriesUrl': seriesUrl,
        'chapterTitle': chapterTitle,
        if (coverUrl != null) 'coverUrl': coverUrl,
      };

  factory HistoryItem.fromJson(Map<String, dynamic> json) => HistoryItem(
        canonicalId: (json['canonicalId'] ?? '').toString(),
        sourceId: (json['sourceId'] ?? '').toString(),
        chapterUrl: (json['chapterUrl'] ?? '').toString(),
        chapterNumber: (json['chapterNumber'] as num?)?.toDouble() ?? 1.0,
        pageIndex: (json['pageIndex'] as num?)?.toInt() ?? 0,
        updatedAt: DateTime.tryParse((json['updatedAt'] ?? '').toString()) ?? DateTime.now().toUtc(),
        totalPages: ((json['totalPages'] as num?)?.toInt() ?? 1).clamp(1, 9999),
        seriesTitle: (json['seriesTitle'] ?? '').toString(),
        seriesUrl: (json['seriesUrl'] ?? '').toString(),
        chapterTitle: (json['chapterTitle'] ?? '').toString(),
        coverUrl: json['coverUrl'] as String?,
      );
}

class HistoryPayload {
  const HistoryPayload({required this.items, required this.updatedAt});

  final List<HistoryItem> items;
  final DateTime updatedAt;

  Map<String, dynamic> toJson() => {
        'items': items.map((e) => e.toJson()).toList(),
        'updatedAt': updatedAt.toUtc().toIso8601String(),
      };

  factory HistoryPayload.fromJson(Map<String, dynamic> json) => HistoryPayload(
        items: ((json['items'] as List<dynamic>?) ?? [])
            .whereType<Map<String, dynamic>>()
            .map(HistoryItem.fromJson)
            .toList(),
        updatedAt: DateTime.tryParse((json['updatedAt'] ?? '').toString()) ?? DateTime.now().toUtc(),
      );
}

class RepositoryConfig {
  const RepositoryConfig({
    required this.id,
    required this.name,
    required this.indexUrl,
    required this.repoType,
    this.enabled = true,
    this.lastRefreshedAt,
  });

  final String id;
  final String name;
  final String indexUrl;
  final String repoType; // 'mihon' | 'mangayomi'
  final bool enabled;
  final DateTime? lastRefreshedAt;
}

class InstalledScriptExtension {
  const InstalledScriptExtension({
    required this.id,
    required this.name,
    required this.lang,
    required this.engineType, // 'mangayomiDart' | 'mangayomiJs'
    required this.version,
    required this.baseUrl,
    required this.sourceCode,
    this.iconUrl,
    this.enabled = true,
  });

  final String id;
  final String name;
  final String lang;
  final String engineType;
  final String version;
  final String baseUrl;
  final String sourceCode;
  final String? iconUrl;
  final bool enabled;
}

enum DownloadStatus { queued, downloading, completed, failed, paused }

class DownloadTask {
  const DownloadTask({
    required this.id,
    required this.canonicalId,
    required this.sourceId,
    required this.seriesTitle,
    required this.chapterUrl,
    required this.chapterTitle,
    required this.chapterNumber,
    required this.status,
    this.downloadedPages = 0,
    this.totalPages = 0,
    this.retryCount = 0,
    this.localDir,
    this.errorMessage,
    required this.updatedAt,
  });

  final String id;
  final String canonicalId;
  final String sourceId;
  final String seriesTitle;
  final String chapterUrl;
  final String chapterTitle;
  final double chapterNumber;
  final DownloadStatus status;
  final int downloadedPages;
  final int totalPages;
  final int retryCount;
  final String? localDir;
  final String? errorMessage;
  final DateTime updatedAt;

  double get progress => totalPages > 0 ? (downloadedPages / totalPages).clamp(0.0, 1.0) : 0.0;
}

String encodePrettyJson(Map<String, dynamic> data) =>
    const JsonEncoder.withIndent('  ').convert(data);
