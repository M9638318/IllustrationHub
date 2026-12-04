import 'package:equatable/equatable.dart';
import 'package:comic_reader/domain/entities/chapter.dart';
import 'package:comic_reader/domain/entities/work.dart';

enum MangaStatus { ongoing, completed, unknown }

/// Lightweight record used by search, discovery, favorites, and the library.
/// The historical class name is retained to avoid a breaking change to the
/// existing comic-reader UI and source adapters. Illustration adapters use
/// [workType] and the additional metadata fields.
class MangaSummary extends Equatable {
  final String id;
  final String sourceId;
  final String title;
  final String coverUrl;
  final String author;
  final List<String> altTitles;
  final String? latestChapter;
  final String? updateTime;
  final Map<String, String>? headers;
  final int? chapterCount;
  final String? popularityText;
  /// Numeric engagement metrics when the source exposes them. Null means unavailable.
  final int? viewCount;
  final int? likeCount;
  final int? downloadCount;
  final String? description;
  final WorkType workType;
  final String? sourceUrl;
  final String? publishedAt;
  final List<String> tags;
  final int? favoriteCount;

  const MangaSummary({
    required this.id,
    required this.sourceId,
    required this.title,
    required this.coverUrl,
    this.author = '',
    this.altTitles = const [],
    this.latestChapter,
    this.updateTime,
    this.headers,
    this.chapterCount,
    this.popularityText,
    this.viewCount,
    this.likeCount,
    this.downloadCount,
    this.description,
    this.workType = WorkType.manga,
    this.sourceUrl,
    this.publishedAt,
    this.tags = const [],
    this.favoriteCount,
  });

  MangaSummary copyWith({
    String? id,
    String? sourceId,
    String? title,
    String? coverUrl,
    String? author,
    List<String>? altTitles,
    String? latestChapter,
    String? updateTime,
    Map<String, String>? headers,
    int? chapterCount,
    String? popularityText,
    int? viewCount,
    int? likeCount,
    int? downloadCount,
    String? description,
    WorkType? workType,
    String? sourceUrl,
    String? publishedAt,
    List<String>? tags,
    int? favoriteCount,
  }) {
    return MangaSummary(
      id: id ?? this.id,
      sourceId: sourceId ?? this.sourceId,
      title: title ?? this.title,
      coverUrl: coverUrl ?? this.coverUrl,
      author: author ?? this.author,
      altTitles: altTitles ?? this.altTitles,
      latestChapter: latestChapter ?? this.latestChapter,
      updateTime: updateTime ?? this.updateTime,
      headers: headers ?? this.headers,
      chapterCount: chapterCount ?? this.chapterCount,
      popularityText: popularityText ?? this.popularityText,
      viewCount: viewCount ?? this.viewCount,
      likeCount: likeCount ?? this.likeCount,
      downloadCount: downloadCount ?? this.downloadCount,
      description: description ?? this.description,
      workType: workType ?? this.workType,
      sourceUrl: sourceUrl ?? this.sourceUrl,
      publishedAt: publishedAt ?? this.publishedAt,
      tags: tags ?? this.tags,
      favoriteCount: favoriteCount ?? this.favoriteCount,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'sourceId': sourceId,
        'title': title,
        'coverUrl': coverUrl,
        'author': author,
        if (headers != null) 'headers': headers,
        'altTitles': altTitles,
        if (latestChapter != null) 'latestChapter': latestChapter,
        if (updateTime != null) 'updateTime': updateTime,
        if (chapterCount != null) 'chapterCount': chapterCount,
        if (popularityText != null) 'popularityText': popularityText,
        if (viewCount != null) 'viewCount': viewCount,
        if (likeCount != null) 'likeCount': likeCount,
        if (downloadCount != null) 'downloadCount': downloadCount,
        if (description != null) 'description': description,
        'workType': workType.name,
        if (sourceUrl != null) 'sourceUrl': sourceUrl,
        if (publishedAt != null) 'publishedAt': publishedAt,
        'tags': tags,
        if (favoriteCount != null) 'favoriteCount': favoriteCount,
      };

  /// Reads both current favorite records and older records that predate
  /// IllustrationHub's `workType` field. Older records safely default to manga.
  factory MangaSummary.fromJson(Map<String, dynamic> json) => MangaSummary(
        id: json['id'] as String? ?? '',
        sourceId: json['sourceId'] as String? ?? '',
        title: json['title'] as String? ?? '',
        coverUrl: json['coverUrl'] as String? ?? '',
        author: json['author'] as String? ?? '',
        headers: json['headers'] is Map
            ? Map<String, String>.from(json['headers'] as Map)
            : null,
        altTitles: (json['altTitles'] as List<dynamic>? ?? [])
            .whereType<String>()
            .toList(),
        latestChapter: json['latestChapter'] as String?,
        updateTime: json['updateTime'] as String?,
        chapterCount: (json['chapterCount'] as num?)?.toInt(),
        popularityText: json['popularityText'] as String?,
        viewCount: (json['viewCount'] as num?)?.toInt(),
        likeCount: (json['likeCount'] as num?)?.toInt(),
        downloadCount: (json['downloadCount'] as num?)?.toInt(),
        description: json['description'] as String?,
        workType: WorkType.fromJson(json['workType']),
        sourceUrl: json['sourceUrl'] as String?,
        publishedAt: json['publishedAt'] as String?,
        tags: (json['tags'] as List<dynamic>? ?? [])
            .whereType<String>()
            .toList(),
        favoriteCount: (json['favoriteCount'] as num?)?.toInt(),
      );

  @override
  List<Object?> get props => [
        id,
        sourceId,
        title,
        coverUrl,
        author,
        altTitles,
        latestChapter,
        updateTime,
        chapterCount,
        popularityText,
        viewCount,
        likeCount,
        downloadCount,
        description,
        workType,
        sourceUrl,
        publishedAt,
        tags,
        favoriteCount,
      ];
}

/// Full source record. The name is retained for compatibility with the
/// existing detail/reader flow; illustration detail responses populate
/// [artworkImages] and set [workType] to [WorkType.illustration].
class MangaDetail extends Equatable {
  final String id;
  final String sourceId;
  final String title;
  final String coverUrl;
  final String? description;
  final String author;
  final List<String> tags;
  final List<String> altTitles;
  final MangaStatus status;
  final String? latestChapter;
  final String? updateTime;
  final Map<String, String>? headers;
  final List<ChapterItem> chapters;
  final WorkType workType;
  final String? sourceUrl;
  final String? publishedAt;
  final int? viewCount;
  final int? likeCount;
  final int? downloadCount;
  final int? favoriteCount;
  final List<ArtworkImage> artworkImages;
  /// Ordered source post IDs for a gallery album (e.g. a Danbooru pool).
  final List<String> artworkPostIds;

  const MangaDetail({
    required this.id,
    required this.sourceId,
    required this.title,
    required this.coverUrl,
    this.description,
    this.author = '',
    this.tags = const [],
    this.altTitles = const [],
    this.status = MangaStatus.unknown,
    this.latestChapter,
    this.updateTime,
    this.headers,
    this.chapters = const [],
    this.workType = WorkType.manga,
    this.sourceUrl,
    this.publishedAt,
    this.viewCount,
    this.likeCount,
    this.downloadCount,
    this.favoriteCount,
    this.artworkImages = const [],
    this.artworkPostIds = const [],
  });

  /// Converts detail metadata into the lightweight record used by search,
  /// favorites, and the unified library.
  MangaSummary toSummary() => MangaSummary(
        id: id,
        sourceId: sourceId,
        title: title,
        coverUrl: coverUrl,
        author: author,
        altTitles: altTitles,
        latestChapter: latestChapter,
        updateTime: updateTime,
        headers: headers,
        chapterCount: workType == WorkType.illustration
            ? (artworkImages.isNotEmpty ? artworkImages.length : artworkPostIds.length)
            : chapters.length,
        viewCount: viewCount,
        likeCount: likeCount,
        downloadCount: downloadCount,
        description: description,
        workType: workType,
        sourceUrl: sourceUrl,
        publishedAt: publishedAt,
        tags: tags,
        favoriteCount: favoriteCount,
      );

  @override
  List<Object?> get props => [
        id,
        sourceId,
        title,
        coverUrl,
        description,
        author,
        tags,
        altTitles,
        status,
        latestChapter,
        updateTime,
        headers,
        chapters,
        workType,
        sourceUrl,
        publishedAt,
        viewCount,
        likeCount,
        downloadCount,
        favoriteCount,
        artworkImages,
        artworkPostIds,
      ];
}

/// Neutral aliases used by new IllustrationHub features. The original class
/// names remain available to keep the existing manga UI/adapters compatible.
typedef WorkSummary = MangaSummary;
typedef WorkDetail = MangaDetail;
