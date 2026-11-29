import 'dart:convert';
import 'package:flutter/foundation.dart';

enum WorkMedium {
  manga,
  manhwa,
  webtoon,
  westernComic,
  indie;

  String get label => switch (this) {
        WorkMedium.manga => 'Manga',
        WorkMedium.manhwa => 'Manhwa',
        WorkMedium.webtoon => 'Webtoon',
        WorkMedium.westernComic => 'Comic',
        WorkMedium.indie => 'Indie',
      };

  static WorkMedium fromWire(String raw) {
    final normalized = raw.toLowerCase().trim();
    return switch (normalized) {
      'manhwa' => WorkMedium.manhwa,
      'webtoon' => WorkMedium.webtoon,
      'westerncomic' || 'western_comic' || 'comic' => WorkMedium.westernComic,
      'indie' => WorkMedium.indie,
      _ => WorkMedium.manga,
    };
  }
}

enum MetadataMode {
  tracker,
  source;

  static MetadataMode fromWire(String raw) =>
      raw == 'source' ? MetadataMode.source : MetadataMode.tracker;
}

enum ReaderMode {
  webtoon,
  continuousVertical,
  ltr,
  rtl,
  doublePageSpread;

  String get label => switch (this) {
        ReaderMode.webtoon => 'Webtoon',
        ReaderMode.continuousVertical => 'Continuous Vertical',
        ReaderMode.ltr => 'Left to Right',
        ReaderMode.rtl => 'Right to Left',
        ReaderMode.doublePageSpread => 'Double-Page Spread',
      };

  static ReaderMode fromWire(String raw) {
    return ReaderMode.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => ReaderMode.webtoon,
    );
  }
}

enum TapZonePreset {
  lShaped,
  kindlish,
  edge,
  leftRightCenter,
  disabled;

  String get label => switch (this) {
        TapZonePreset.lShaped => 'L-Shaped',
        TapZonePreset.kindlish => 'Kindlish',
        TapZonePreset.edge => 'Edge',
        TapZonePreset.leftRightCenter => 'Left / Right / Center',
        TapZonePreset.disabled => 'Disabled',
      };
}

enum ShelfViewMode { grid, list, compact }

enum DownloadStatus { queued, downloading, paused, completed, failed }

enum ConflictStrategy { mergeHighest, overwriteLocal, skipExisting }

@immutable
class WorkRecord {
  final String workKey;
  final String title;
  final List<String> altTitles;
  final WorkMedium medium;
  final String status;
  final String coverUrl;
  final String bannerUrl;
  final String synopsis;
  final String author;
  final String artist;
  final List<String> genres;
  final List<String> vibeTags;
  final String sourceId;
  final String sourceUrl;
  final MetadataMode metadataMode;
  final Map<String, dynamic> customOverrides;
  final bool inShelf;
  final String? trackerStatus;
  final double? personalScore;
  final ReaderMode? preferredReaderMode;
  final int addedAt;
  final int updatedAt;

  const WorkRecord({
    required this.workKey,
    required this.title,
    this.altTitles = const [],
    this.medium = WorkMedium.manga,
    this.status = 'Ongoing',
    this.coverUrl = '',
    this.bannerUrl = '',
    this.synopsis = '',
    this.author = '',
    this.artist = '',
    this.genres = const [],
    this.vibeTags = const [],
    this.sourceId = 'local_vault',
    this.sourceUrl = '',
    this.metadataMode = MetadataMode.tracker,
    this.customOverrides = const {},
    this.inShelf = false,
    this.trackerStatus,
    this.personalScore,
    this.preferredReaderMode,
    required this.addedAt,
    required this.updatedAt,
  });

  String get displayTitle => (customOverrides['title'] as String?)?.isNotEmpty == true
      ? customOverrides['title'] as String
      : title;

  String get displaySynopsis => (customOverrides['synopsis'] as String?)?.isNotEmpty == true
      ? customOverrides['synopsis'] as String
      : synopsis;

  String get displayAuthor => (customOverrides['author'] as String?)?.isNotEmpty == true
      ? customOverrides['author'] as String
      : author;

  WorkRecord copyWith({
    String? title,
    List<String>? altTitles,
    WorkMedium? medium,
    String? status,
    String? coverUrl,
    String? bannerUrl,
    String? synopsis,
    String? author,
    String? artist,
    List<String>? genres,
    List<String>? vibeTags,
    String? sourceId,
    String? sourceUrl,
    MetadataMode? metadataMode,
    Map<String, dynamic>? customOverrides,
    bool? inShelf,
    String? trackerStatus,
    double? personalScore,
    ReaderMode? preferredReaderMode,
    int? updatedAt,
  }) {
    return WorkRecord(
      workKey: workKey,
      title: title ?? this.title,
      altTitles: altTitles ?? this.altTitles,
      medium: medium ?? this.medium,
      status: status ?? this.status,
      coverUrl: coverUrl ?? this.coverUrl,
      bannerUrl: bannerUrl ?? this.bannerUrl,
      synopsis: synopsis ?? this.synopsis,
      author: author ?? this.author,
      artist: artist ?? this.artist,
      genres: genres ?? this.genres,
      vibeTags: vibeTags ?? this.vibeTags,
      sourceId: sourceId ?? this.sourceId,
      sourceUrl: sourceUrl ?? this.sourceUrl,
      metadataMode: metadataMode ?? this.metadataMode,
      customOverrides: customOverrides ?? this.customOverrides,
      inShelf: inShelf ?? this.inShelf,
      trackerStatus: trackerStatus ?? this.trackerStatus,
      personalScore: personalScore ?? this.personalScore,
      preferredReaderMode: preferredReaderMode ?? this.preferredReaderMode,
      addedAt: addedAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'work_key': workKey,
        'title': title,
        'alt_titles': altTitles,
        'medium': medium.name,
        'status': status,
        'cover_url': coverUrl,
        'banner_url': bannerUrl,
        'synopsis': synopsis,
        'author': author,
        'artist': artist,
        'genres': genres,
        'vibe_tags': vibeTags,
        'source_id': sourceId,
        'source_url': sourceUrl,
        'metadata_mode': metadataMode.name,
        'custom_overrides': customOverrides,
        'in_shelf': inShelf,
        'tracker_status': trackerStatus,
        'personal_score': personalScore,
        'preferred_reader_mode': preferredReaderMode?.name,
        'added_at': addedAt,
        'updated_at': updatedAt,
      };

  factory WorkRecord.fromJson(Map<String, dynamic> json) => WorkRecord(
        workKey: json['work_key'] as String,
        title: json['title'] as String? ?? 'Untitled',
        altTitles: _stringList(json['alt_titles']),
        medium: WorkMedium.fromWire(json['medium'] as String? ?? 'manga'),
        status: json['status'] as String? ?? 'Ongoing',
        coverUrl: json['cover_url'] as String? ?? '',
        bannerUrl: json['banner_url'] as String? ?? '',
        synopsis: json['synopsis'] as String? ?? '',
        author: json['author'] as String? ?? '',
        artist: json['artist'] as String? ?? '',
        genres: _stringList(json['genres']),
        vibeTags: _stringList(json['vibe_tags']),
        sourceId: json['source_id'] as String? ?? 'local_vault',
        sourceUrl: json['source_url'] as String? ?? '',
        metadataMode: MetadataMode.fromWire(json['metadata_mode'] as String? ?? 'tracker'),
        customOverrides: (json['custom_overrides'] as Map?)?.cast<String, dynamic>() ?? const {},
        inShelf: json['in_shelf'] == true || json['in_shelf'] == 1,
        trackerStatus: json['tracker_status'] as String?,
        personalScore: (json['personal_score'] as num?)?.toDouble(),
        preferredReaderMode: json['preferred_reader_mode'] != null
            ? ReaderMode.fromWire(json['preferred_reader_mode'] as String)
            : null,
        addedAt: (json['added_at'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
        updatedAt: (json['updated_at'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
      );

  static List<String> _stringList(dynamic value) {
    if (value is List) return value.map((e) => e.toString()).toList();
    if (value is String && value.isNotEmpty) {
      try {
        final decoded = jsonDecode(value);
        if (decoded is List) return decoded.map((e) => e.toString()).toList();
      } catch (_) {}
    }
    return const [];
  }
}

@immutable
class ExternalIdRecord {
  final String workKey;
  final String provider; // anilist, mal, kitsu, mangadex, comicvine, isbn
  final String externalId;
  final String? remoteStatus;
  final double? remoteProgress;
  final double? remoteScore;
  final int? lastSyncedAt;

  const ExternalIdRecord({
    required this.workKey,
    required this.provider,
    required this.externalId,
    this.remoteStatus,
    this.remoteProgress,
    this.remoteScore,
    this.lastSyncedAt,
  });

  Map<String, dynamic> toJson() => {
        'work_key': workKey,
        'provider': provider,
        'external_id': externalId,
        'remote_status': remoteStatus,
        'remote_progress': remoteProgress,
        'remote_score': remoteScore,
        'last_synced_at': lastSyncedAt,
      };
}

@immutable
class UnitRecord {
  final String unitId;
  final String workKey;
  final String unitType; // chapter, episode, issue
  final double unitNum;
  final double? volumeNum;
  final String title;
  final String scanlator;
  final String url;
  final int uploadedAt;
  final bool isRead;
  final int lastPageRead;
  final int totalPages;
  final bool isBookmarked;
  final bool isDownloaded;
  final String? localPath;

  const UnitRecord({
    required this.unitId,
    required this.workKey,
    this.unitType = 'chapter',
    required this.unitNum,
    this.volumeNum,
    required this.title,
    this.scanlator = '',
    required this.url,
    required this.uploadedAt,
    this.isRead = false,
    this.lastPageRead = 0,
    this.totalPages = 0,
    this.isBookmarked = false,
    this.isDownloaded = false,
    this.localPath,
  });

  String get formattedNumber {
    if (unitNum == unitNum.truncateToDouble()) {
      return unitNum.toInt().toString();
    }
    return unitNum.toString();
  }

  String get shortPrefix => switch (unitType) {
        'episode' => 'Ep.',
        'issue' => '#',
        _ => 'Ch.',
      };

  double get progressFraction {
    if (isRead) return 1.0;
    if (totalPages <= 0) return 0.0;
    return ((lastPageRead + 1) / totalPages).clamp(0.0, 1.0);
  }

  UnitRecord copyWith({
    bool? isRead,
    int? lastPageRead,
    int? totalPages,
    bool? isBookmarked,
    bool? isDownloaded,
    String? localPath,
  }) {
    return UnitRecord(
      unitId: unitId,
      workKey: workKey,
      unitType: unitType,
      unitNum: unitNum,
      volumeNum: volumeNum,
      title: title,
      scanlator: scanlator,
      url: url,
      uploadedAt: uploadedAt,
      isRead: isRead ?? this.isRead,
      lastPageRead: lastPageRead ?? this.lastPageRead,
      totalPages: totalPages ?? this.totalPages,
      isBookmarked: isBookmarked ?? this.isBookmarked,
      isDownloaded: isDownloaded ?? this.isDownloaded,
      localPath: localPath ?? this.localPath,
    );
  }

  Map<String, dynamic> toJson() => {
        'unit_id': unitId,
        'work_key': workKey,
        'unit_type': unitType,
        'unit_num': unitNum,
        'volume_num': volumeNum,
        'title': title,
        'scanlator': scanlator,
        'url': url,
        'uploaded_at': uploadedAt,
        'is_read': isRead,
        'last_page_read': lastPageRead,
        'total_pages': totalPages,
        'is_bookmarked': isBookmarked,
        'is_downloaded': isDownloaded,
        'local_path': localPath,
      };
}

@immutable
class CategoryRecord {
  final String categoryId;
  final String name;
  final int sortOrder;
  final bool isHidden;
  final String sortMode;
  final int filterFlags;

  const CategoryRecord({
    required this.categoryId,
    required this.name,
    required this.sortOrder,
    this.isHidden = false,
    this.sortMode = 'alphabetical',
    this.filterFlags = 0,
  });

  Map<String, dynamic> toJson() => {
        'category_id': categoryId,
        'name': name,
        'sort_order': sortOrder,
        'is_hidden': isHidden,
        'sort_mode': sortMode,
        'filter_flags': filterFlags,
      };
}

@immutable
class ReadingHistoryEntry {
  final int historyId;
  final String workKey;
  final String unitId;
  final int readAt;
  final int pagesRead;
  final String workTitle;
  final String coverUrl;
  final String sourceId;
  final double unitNum;
  final String unitType;
  final String unitTitle;
  final int lastPageRead;
  final int totalPages;

  const ReadingHistoryEntry({
    required this.historyId,
    required this.workKey,
    required this.unitId,
    required this.readAt,
    required this.pagesRead,
    required this.workTitle,
    required this.coverUrl,
    required this.sourceId,
    required this.unitNum,
    required this.unitType,
    required this.unitTitle,
    required this.lastPageRead,
    required this.totalPages,
  });
}

@immutable
class DownloadTaskRecord {
  final String taskId;
  final String workKey;
  final String unitId;
  final DownloadStatus status;
  final double progress;
  final int queueOrder;
  final String? errorMsg;

  const DownloadTaskRecord({
    required this.taskId,
    required this.workKey,
    required this.unitId,
    required this.status,
    required this.progress,
    required this.queueOrder,
    this.errorMsg,
  });
}

@immutable
class SyncPolicyRecord {
  final String fieldKey;
  final String label;
  final bool localOnly;
  final bool syncTrackers;
  final bool publishSocial;

  const SyncPolicyRecord({
    required this.fieldKey,
    required this.label,
    required this.localOnly,
    required this.syncTrackers,
    required this.publishSocial,
  });

  SyncPolicyRecord copyWith({
    bool? localOnly,
    bool? syncTrackers,
    bool? publishSocial,
  }) {
    return SyncPolicyRecord(
      fieldKey: fieldKey,
      label: label,
      localOnly: localOnly ?? this.localOnly,
      syncTrackers: syncTrackers ?? this.syncTrackers,
      publishSocial: publishSocial ?? this.publishSocial,
    );
  }
}

@immutable
class MutationQueueRecord {
  final int mutationId;
  final String target; // anilist, mal, social, gist
  final String payloadJson;
  final int retryAfter;
  final int attempts;

  const MutationQueueRecord({
    required this.mutationId,
    required this.target,
    required this.payloadJson,
    required this.retryAfter,
    required this.attempts,
  });
}

@immutable
class RepoStoreRecord {
  final String repoUrl;
  final String name;
  final String format; // mangayomi, mihon, kotatsu
  final bool enabled;
  final bool trusted;
  final int? lastRefreshedAt;

  const RepoStoreRecord({
    required this.repoUrl,
    required this.name,
    required this.format,
    this.enabled = true,
    this.trusted = true,
    this.lastRefreshedAt,
  });

  Map<String, dynamic> toJson() => {
        'repo_url': repoUrl,
        'name': name,
        'format': format,
        'enabled': enabled,
        'trusted': trusted,
        'last_refreshed_at': lastRefreshedAt,
      };
}

@immutable
class UpdateErrorRecord {
  final String workKey;
  final String workTitle;
  final String sourceId;
  final String sourceUrl;
  final String message;
  final int failedAt;

  const UpdateErrorRecord({
    required this.workKey,
    required this.workTitle,
    required this.sourceId,
    required this.sourceUrl,
    required this.message,
    required this.failedAt,
  });
}

@immutable
class ReaderColorFilterState {
  final bool enabled;
  final double warmAmber; // 0..1
  final double softwareDim; // 0..0.75
  final double contrastBoost; // 0.8..1.6
  final bool eInkGrayscale;
  final bool invert;

  const ReaderColorFilterState({
    this.enabled = false,
    this.warmAmber = 0.0,
    this.softwareDim = 0.0,
    this.contrastBoost = 1.0,
    this.eInkGrayscale = false,
    this.invert = false,
  });

  ReaderColorFilterState copyWith({
    bool? enabled,
    double? warmAmber,
    double? softwareDim,
    double? contrastBoost,
    bool? eInkGrayscale,
    bool? invert,
  }) {
    return ReaderColorFilterState(
      enabled: enabled ?? this.enabled,
      warmAmber: warmAmber ?? this.warmAmber,
      softwareDim: softwareDim ?? this.softwareDim,
      contrastBoost: contrastBoost ?? this.contrastBoost,
      eInkGrayscale: eInkGrayscale ?? this.eInkGrayscale,
      invert: invert ?? this.invert,
    );
  }
}

@immutable
class SocialComment {
  final String id;
  final String workKey;
  final double? unitNum;
  final String authorHandle;
  final String? replyTo;
  final String body;
  final bool hasSpoiler;
  final double? authorProgress;
  final int likeCount;
  final bool likedByMe;
  final int createdAt;

  const SocialComment({
    required this.id,
    required this.workKey,
    this.unitNum,
    required this.authorHandle,
    this.replyTo,
    required this.body,
    this.hasSpoiler = false,
    this.authorProgress,
    this.likeCount = 0,
    this.likedByMe = false,
    required this.createdAt,
  });

  SocialComment copyWith({int? likeCount, bool? likedByMe}) => SocialComment(
        id: id,
        workKey: workKey,
        unitNum: unitNum,
        authorHandle: authorHandle,
        replyTo: replyTo,
        body: body,
        hasSpoiler: hasSpoiler,
        authorProgress: authorProgress,
        likeCount: likeCount ?? this.likeCount,
        likedByMe: likedByMe ?? this.likedByMe,
        createdAt: createdAt,
      );
}

@immutable
class StackItem {
  final String workKey;
  final String title;
  final String coverUrl;
  final String note;

  const StackItem({
    required this.workKey,
    required this.title,
    this.coverUrl = '',
    this.note = '',
  });
}

@immutable
class SocialStack {
  final String id;
  final String authorHandle;
  final String title;
  final String description;
  final List<StackItem> items;
  final int likeCount;
  final int createdAt;

  const SocialStack({
    required this.id,
    required this.authorHandle,
    required this.title,
    required this.description,
    required this.items,
    this.likeCount = 0,
    required this.createdAt,
  });
}

@immutable
class SocialClip {
  final String id;
  final String workKey;
  final String authorHandle;
  final String youtubeId;
  final String title;
  final int createdAt;

  const SocialClip({
    required this.id,
    required this.workKey,
    required this.authorHandle,
    required this.youtubeId,
    required this.title,
    required this.createdAt,
  });
}

@immutable
class FourAxisRating {
  final double story;
  final double art;
  final double pacing;
  final double characters;

  const FourAxisRating({
    this.story = 8.0,
    this.art = 8.0,
    this.pacing = 8.0,
    this.characters = 8.0,
  });

  double get average => (story + art + pacing + characters) / 4.0;
}

@immutable
class BuddyClub {
  final String clubId;
  final String name;
  final String workKey;
  final String workTitle;
  final double checkpointUnit;
  final int memberCount;
  final bool isPrivate;
  final String? nostrRelayUrl;

  const BuddyClub({
    required this.clubId,
    required this.name,
    required this.workKey,
    required this.workTitle,
    required this.checkpointUnit,
    required this.memberCount,
    this.isPrivate = false,
    this.nostrRelayUrl,
  });
}
