import 'dart:async';

import 'package:comic_reader/core/models/fetch_config.dart';
import 'package:comic_reader/data/sources/manga_source.dart';
import 'package:comic_reader/data/sources/artwork_album_source.dart';
import 'package:comic_reader/domain/entities/entities.dart';

/// Read-only Danbooru adapter. It supports both individual posts and ordered
/// multi-post pools using the documented Posts and Pools read APIs.
class DanbooruSource extends MangaSource implements ArtworkAlbumSource {
  @override
  DetailTagSearchMode get detailTagSearchMode =>
      DetailTagSearchMode.nativeAnd;

  static const String sourceId = 'danbooru';
  static const String _baseUrl = 'https://danbooru.donmai.us';
  final Map<String, List<String>> _poolPostIdsByWorkId = {};
  String? _danbooruUserId;
  Future<void> _requestGate = Future<void>.value();
  DateTime? _lastRequestStartedAt;

  @override
  String get id => sourceId;
  @override
  String get name => 'Danbooru';
  @override
  String get shortName => 'DB';
  @override
  String? get description => 'Danbooru 插画与标签检索';
  @override
  double get score => 4.0;
  @override
  String? get href => _baseUrl;
  @override
  bool get isAdult => true;
  @override
  int get batchDelay => 1000;

  /// Space request starts by roughly one second, including concurrent search
  /// operations. Danbooru asks API clients to stay near this rate for sustained use.
  @override
  Future<void> ensureReady() {
    final previous = _requestGate;
    final next = Completer<void>();
    _requestGate = next.future;
    return _reserveRequestSlot(previous, next);
  }

  Future<void> _reserveRequestSlot(
    Future<void> previous,
    Completer<void> next,
  ) async {
    await previous;
    try {
      final last = _lastRequestStartedAt;
      if (last != null) {
        final wait = last.add(const Duration(seconds: 1)).difference(DateTime.now());
        if (wait > Duration.zero) await Future<void>.delayed(wait);
      }
      _lastRequestStartedAt = DateTime.now();
    } finally {
      next.complete();
    }
  }

  @override
  Set<WorkType> get supportedWorkTypes => const {WorkType.illustration};
  /// Danbooru asks API clients to identify themselves with a unique User-Agent
  /// containing the caller's Danbooru numeric user ID. The ID is configured
  /// by the user in Settings; it is not an API key and is not secret.
  String? get danbooruUserId => _danbooruUserId;

  @override
  String? get userAgent => defaultHeaders['User-Agent'];

  @override
  Map<String, String> get defaultHeaders => {
        'Accept': 'application/json',
        'Referer': 'https://danbooru.donmai.us/',
        'User-Agent': _danbooruUserId == null
            ? 'IllustrationHub/1.4.1 (Danbooru API client; user ID not configured)'
            : 'IllustrationHub/1.4.1 (user #$_danbooruUserId)',
      };

  /// Danbooru may serve a Cloudflare interstitial instead of JSON. Use the
  /// shared on-device WebView session on native platforms so its JS challenge
  /// and TLS fingerprint are consistent with subsequent API fetches.
  @override
  bool get needsCloudflare => true;

  @override
  bool get usesWebViewFetch => true;

  @override
  String? get cloudflareUrl => _baseUrl;

  @override
  void syncExtraData(Map<String, dynamic> data) {
    final rawUserId = data['danbooruUserId'] ?? data['userId'];
    if (rawUserId != null) {
      final normalized = rawUserId.toString().trim();
      _danbooruUserId = RegExp(r'^\d+$').hasMatch(normalized)
          ? normalized
          : null;
    }

    // Preserve cookies saved by the existing in-app verification WebView, but
    // do not replace Danbooru's documented client-identifying User-Agent with
    // the generic browser User-Agent captured from that page.
    final safeData = Map<String, dynamic>.from(data)..remove('userAgent');
    super.syncExtraData(safeData);
  }

  @override
  List<FilterOption> get discoveryFilters => const [
        FilterOption(
          name: 'order',
          label: '排序',
          defaultValue: 'order:rank',
          choices: [
            FilterChoice(label: '推荐', value: 'order:rank'),
            FilterChoice(label: '最新', value: 'order:updated_at'),
            FilterChoice(label: '评分最高', value: 'order:score'),
            FilterChoice(label: '收藏最多', value: 'order:favcount'),
          ],
        ),
        FilterOption(
          name: 'content_type',
          label: '内容类型',
          defaultValue: 'posts',
          choices: [
            FilterChoice(label: '单张插画', value: 'posts'),
            FilterChoice(label: '多图作品组', value: 'pools'),
          ],
        ),
        FilterOption(
          name: 'rating',
          label: '内容等级',
          defaultValue: 'g',
          choices: [
            FilterChoice(label: '安全', value: 'g'),
            FilterChoice(label: '轻度暗示', value: 's'),
            FilterChoice(label: '成人', value: 'q'),
            FilterChoice(label: '露骨', value: 'e'),
            FilterChoice(label: '全部等级', value: 'all'),
          ],
        ),
      ];

  @override
  List<FilterOption> get searchFilters => discoveryFilters;

  @override
  FetchConfig prepareDiscoveryFetch(int page, Map<String, String> filters) {
    if (filters['content_type'] == 'pools') return _poolsFetch('', page);
    return _postsFetch(_buildTags('', filters, defaultOrder: 'order:rank'), page);
  }

  @override
  List<MangaSummary> parseDiscovery(dynamic response) => _parsePosts(response);

  @override
  FetchConfig prepareSearchFetch(
    String keyword,
    int page,
    Map<String, String> filters,
  ) => filters['content_type'] == 'pools'
      ? _poolsFetch(keyword, page)
      : _postsFetch(_buildTags(keyword, filters, defaultOrder: ''), page);

  @override
  List<MangaSummary> parseSearch(dynamic response) => _parsePosts(response);

  @override
  FetchConfig prepareMangaInfoFetch(String mangaId) {
    if (handlesArtworkAlbum(mangaId)) {
      return FetchConfig(url: '$_baseUrl/pools/${_poolId(mangaId)}.json');
    }
    return FetchConfig(url: '$_baseUrl/posts/$mangaId.json');
  }

  @override
  MangaDetail parseMangaInfo(dynamic response, String mangaId) {
    final record = _asMap(response);
    if (handlesArtworkAlbum(mangaId)) return _parsePoolDetail(record, mangaId);
    final post = record;
    final summary = _parseSummary(post);
    final image = _parseArtworkImage(post, mangaId);
    return MangaDetail(
      id: summary.id,
      sourceId: sourceId,
      title: summary.title,
      coverUrl: summary.coverUrl,
      description: _string(post['artist_commentary_desc']),
      author: summary.author,
      tags: summary.tags,
      status: MangaStatus.completed,
      updateTime: summary.updateTime,
      chapters: [
        ChapterItem(id: 'artwork', mangaId: mangaId, title: '查看原图'),
      ],
      workType: WorkType.illustration,
      sourceUrl: summary.sourceUrl,
      publishedAt: summary.publishedAt,
      likeCount: summary.likeCount,
      favoriteCount: summary.favoriteCount,
      artworkImages: image == null ? const [] : [image],
    );
  }

  @override
  FetchConfig? prepareChapterListFetch(String mangaId, int page) => null;

  @override
  ChapterListResult parseChapterList(dynamic response, String mangaId) =>
      ChapterListResult(chapters: [
        ChapterItem(id: 'artwork', mangaId: mangaId, title: '查看原图'),
      ]);

  @override
  FetchConfig prepareChapterFetch(
    String mangaId,
    String chapterId,
    int page, {
    dynamic extra,
  }) => handlesArtworkAlbum(mangaId)
      ? FetchConfig(
          url: '$_baseUrl/posts.json',
          queryParameters: {
            'tags': 'pool:${_poolId(mangaId)}',
            'limit': 200,
          },
        )
      : FetchConfig(url: '$_baseUrl/posts/$mangaId.json');

  @override
  ChapterResult parseChapter(
    dynamic response,
    String mangaId,
    String chapterId,
    int page,
  ) {
    final images = handlesArtworkAlbum(mangaId)
        ? parseArtworkImages(response, MangaDetail(
            id: mangaId, sourceId: sourceId, title: '', coverUrl: '',
            artworkPostIds: _poolPostIdsByWorkId[mangaId] ?? const [],
          ))
        : (() {
            final image = _parseArtworkImage(_asMap(response), mangaId);
            return image == null ? <ArtworkImage>[] : [image];
          })();
    if (images.isEmpty) {
      throw FormatException('Danbooru work $mangaId has no accessible image URLs');
    }
    return ChapterResult(
      chapter: Chapter(
        id: chapterId,
        mangaId: mangaId,
        title: handlesArtworkAlbum(mangaId) ? '作品组原图' : '原图',
        images: images.map((image) => ChapterImage(
          url: image.imageUrl, headers: image.headers,
        )).toList(),
        headers: defaultHeaders,
      ),
    );
  }

  @override
  String? getChapterWebUrl(String mangaId, String chapterId) =>
      handlesArtworkAlbum(mangaId)
          ? '$_baseUrl/pools/${_poolId(mangaId)}'
          : '$_baseUrl/posts/$mangaId';

  @override
  bool handlesArtworkAlbum(String workId) => workId.startsWith('pool_');

  String _poolId(String workId) => workId.substring('pool_'.length);

  @override
  FetchConfig prepareArtworkImagesFetch(
    String workId,
    MangaDetail detail, {
    int page = 1,
  }) => FetchConfig(
        url: '$_baseUrl/posts.json',
        queryParameters: {
          'tags': 'pool:${_poolId(workId)}',
          'page': page,
          'limit': 200,
        },
      );

  @override
  List<ArtworkImage> parseArtworkImages(dynamic response, MangaDetail detail) {
    if (response is! List) return const [];
    final images = <ArtworkImage>[];
    for (final item in response) {
      if (item is! Map) continue;
      final image = _parseArtworkImage(Map<String, dynamic>.from(item), '');
      if (image != null) images.add(image);
    }
    if (detail.artworkPostIds.isNotEmpty) {
      final order = <String, int>{
        for (var i = 0; i < detail.artworkPostIds.length; i++)
          detail.artworkPostIds[i]: i,
      };
      images.sort((a, b) =>
          (order[a.id] ?? 1 << 30).compareTo(order[b.id] ?? 1 << 30));
    }
    return images;
  }

  MangaDetail _parsePoolDetail(Map<String, dynamic> pool, String workId) {
    final id = _string(pool['id']).isEmpty ? _poolId(workId) : _string(pool['id']);
    final postIds = (pool['post_ids'] as List? ?? [])
        .map((value) => value.toString())
        .toList();
    _poolPostIdsByWorkId[workId] = postIds;
    return MangaDetail(
      id: workId,
      sourceId: sourceId,
      title: _string(pool['name']).isEmpty ? 'Danbooru Pool #$id' : _string(pool['name']),
      coverUrl: '',
      description: _string(pool['description']),
      status: MangaStatus.completed,
      updateTime: _string(pool['updated_at']),
      publishedAt: _string(pool['created_at']),
      workType: WorkType.illustration,
      sourceUrl: '$_baseUrl/pools/$id',
      chapters: [
        ChapterItem(
          id: 'artwork',
          mangaId: workId,
          title: '浏览 ${postIds.length} 张图片',
        ),
      ],
      artworkPostIds: postIds,
    );
  }

  FetchConfig _poolsFetch(String keyword, int page) => FetchConfig(
        url: '$_baseUrl/pools.json',
        queryParameters: {
          if (keyword.trim().isNotEmpty)
            'search[post_tags_match]': keyword.trim(),
          'search[order]': 'post_count',
          'page': page,
          'limit': 30,
        },
      );

  FetchConfig _postsFetch(String tags, int page) => FetchConfig(
        url: '$_baseUrl/posts.json',
        queryParameters: {'tags': tags, 'page': page, 'limit': 30},
      );

  String _buildTags(
    String keyword,
    Map<String, String> filters, {
    required String defaultOrder,
  }) {
    final parts = <String>[];
    if (keyword.trim().isNotEmpty) parts.add(keyword.trim());
    final rating = filters['rating'] ?? 'g';
    if (rating.isNotEmpty && rating != 'all') parts.add('rating:$rating');
    final order = filters['order'] ?? defaultOrder;
    if (order.isNotEmpty) parts.add(order);
    return parts.join(' ').trim();
  }

  List<MangaSummary> _parsePosts(dynamic response) {
    if (response is! List) return const [];
    if (response.isNotEmpty && response.first is Map &&
        (response.first as Map).containsKey('post_ids')) {
      return response.whereType<Map>().map((item) => _parsePoolSummary(
        Map<String, dynamic>.from(item),
      )).toList();
    }
    final results = <MangaSummary>[];
    for (final item in response) {
      if (item is! Map) continue;
      try {
        final summary = _parseSummary(Map<String, dynamic>.from(item));
        if (summary.coverUrl.isNotEmpty) results.add(summary);
      } catch (_) {
        // Skip an invalid post without discarding the rest of the page.
      }
    }
    return results;
  }

  MangaSummary _parsePoolSummary(Map<String, dynamic> pool) {
    final id = _string(pool['id']);
    final title = _string(pool['name']);
    final postIds = pool['post_ids'] as List? ?? const [];
    final updated = _string(pool['updated_at']);
    return MangaSummary(
      id: 'pool_$id',
      sourceId: sourceId,
      title: title.isEmpty ? 'Danbooru Pool #$id' : title,
      coverUrl: '',
      headers: defaultHeaders,
      updateTime: updated.isNotEmpty ? updated : _string(pool['created_at']),
      publishedAt: _string(pool['created_at']),
      chapterCount: postIds.length,
      description: _string(pool['description']),
      workType: WorkType.illustration,
      sourceUrl: '$_baseUrl/pools/$id',
    );
  }

  MangaSummary _parseSummary(Map<String, dynamic> post) {
    final id = _string(post['id']);
    final cover = _firstString(post, const [
      'preview_file_url',
      'large_file_url',
      'file_url',
    ]);
    final artists = _tags(post['tag_string_artist']);
    final author = artists.join(', ');
    final title = author.isEmpty ? 'Danbooru #$id' : '$author · Post #$id';
    final createdAt = _string(post['created_at']);
    final updatedAt = _string(post['updated_at']);
    final favoriteCount = _int(post['fav_count']);
    final score = _int(post['score']);

    return MangaSummary(
      id: id,
      sourceId: sourceId,
      title: title,
      coverUrl: cover,
      author: author,
      headers: defaultHeaders,
      updateTime: updatedAt.isNotEmpty ? updatedAt : createdAt,
      chapterCount: 1,
      popularityText: score == null ? null : 'Score $score',
      likeCount: favoriteCount,
      favoriteCount: favoriteCount,
      description: _string(post['artist_commentary_desc']),
      workType: WorkType.illustration,
      sourceUrl: '$_baseUrl/posts/$id',
      publishedAt: createdAt,
      tags: _tags(post['tag_string']),
    );
  }

  ArtworkImage? _parseArtworkImage(
    Map<String, dynamic> post,
    String fallbackId,
  ) {
    final original = _firstString(post, const [
      'file_url',
      'large_file_url',
      'preview_file_url',
    ]);
    if (original.isEmpty) return null;
    final preview = _firstString(post, const [
      'preview_file_url',
      'large_file_url',
      'file_url',
    ]);
    final ext = _string(post['file_ext']).toLowerCase();
    return ArtworkImage(
      id: _string(post['id']).isEmpty ? fallbackId : _string(post['id']),
      imageUrl: original,
      previewUrl: preview,
      width: _int(post['image_width']),
      height: _int(post['image_height']),
      fileSize: _int(post['file_size']),
      mimeType: ext.isEmpty ? null : (ext == 'jpg' ? 'image/jpeg' : 'image/$ext'),
      headers: defaultHeaders,
    );
  }

  Map<String, dynamic> _asMap(dynamic response) {
    if (response is Map<String, dynamic>) return response;
    if (response is Map) return Map<String, dynamic>.from(response);
    throw const FormatException('Unexpected Danbooru API response');
  }

  List<String> _tags(dynamic value) => _string(value)
      .split(RegExp(r'\s+'))
      .where((tag) => tag.isNotEmpty)
      .toList();

  String _firstString(Map<String, dynamic> data, List<String> keys) {
    for (final key in keys) {
      final value = _string(data[key]);
      if (value.isNotEmpty && value != 'null') return value;
    }
    return '';
  }

  String _string(dynamic value) => value?.toString() ?? '';

  int? _int(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }
}
