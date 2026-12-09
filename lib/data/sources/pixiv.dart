import 'dart:convert';

import 'package:comic_reader/core/models/fetch_config.dart';
import 'package:comic_reader/data/auth/pixiv_auth_service.dart';
import 'package:comic_reader/data/sources/manga_source.dart';
import 'package:comic_reader/domain/entities/entities.dart';

/// Pixiv illustration adapter. Authentication is user-controlled PKCE OAuth;
/// no Pixiv username or password is collected by IllustrationHub.
class PixivSource extends MangaSource {
  @override
  DetailTagSearchMode get detailTagSearchMode =>
      DetailTagSearchMode.nativeAnd;

  @override
  Map<String, String> get detailTagSearchFilters => const {
    'target': 'partial_match_for_tags',
  };

  static const String sourceId = 'pixiv';
  static const String _api = 'https://app-api.pixiv.net';
  static const String _web = 'https://www.pixiv.net';

  final PixivAuthService authService;

  PixivSource({required this.authService});

  @override
  String get id => sourceId;
  @override
  String get name => 'Pixiv';
  @override
  String get shortName => 'PX';
  @override
  String? get description => 'Pixiv 插画、多图作品与作者搜索（需要登录）';
  @override
  double get score => 4.8;
  @override
  String? get href => _web;
  @override
  bool get requiresLogin => true;
  @override
  bool get isAuthenticated => authService.isAuthenticated;
  @override
  bool get isAdult => false;
  @override
  Set<WorkType> get supportedWorkTypes => const {WorkType.illustration};
  @override
  int get batchDelay => 500;

  @override
  Future<void> ensureReady() => authService.ensureValidToken();

  @override
  Map<String, String> get defaultHeaders => {
        'Authorization': 'Bearer ${authService.accessToken}',
        'Accept': 'application/json',
        'App-OS': 'Android',
        'App-OS-Version': '12',
        'App-Version': '5.0.166',
        'User-Agent': 'PixivAndroidApp/5.0.166 (Android 12; IllustrationHub)',
        'Referer': 'https://www.pixiv.net/',
      };

  @override
  List<FilterOption> get discoveryFilters => const [
        FilterOption(
          name: 'mode',
          label: '排行榜',
          defaultValue: 'day',
          choices: [
            FilterChoice(label: '日榜', value: 'day'),
            FilterChoice(label: '周榜', value: 'week'),
            FilterChoice(label: '月榜', value: 'month'),
            FilterChoice(label: '周新人榜', value: 'week_rookie'),
            FilterChoice(label: '原创作品榜', value: 'week_original'),
          ],
        ),
      ];

  @override
  List<FilterOption> get searchFilters => const [
        FilterOption(
          name: 'sort',
          label: '排序',
          defaultValue: 'date_desc',
          choices: [
            FilterChoice(label: '最新', value: 'date_desc'),
            FilterChoice(label: '最早', value: 'date_asc'),
            FilterChoice(label: '人气', value: 'popular_desc'),
          ],
        ),
        FilterOption(
          name: 'target',
          label: '搜索范围',
          defaultValue: 'partial_match_for_tags',
          choices: [
            FilterChoice(label: '标签部分匹配', value: 'partial_match_for_tags'),
            FilterChoice(label: '标签完全匹配', value: 'exact_match_for_tags'),
            FilterChoice(label: '标题与简介', value: 'title_and_caption'),
          ],
        ),
      ];

  @override
  FetchConfig prepareDiscoveryFetch(int page, Map<String, String> filters) =>
      FetchConfig(
        url: '$_api/v1/illust/ranking',
        queryParameters: {
          'mode': filters['mode'] ?? 'day',
          'filter': 'for_android',
          'offset': (page - 1) * 30,
        },
      );

  @override
  List<MangaSummary> parseDiscovery(dynamic response) => _parseIllustList(response);

  @override
  FetchConfig prepareSearchFetch(
    String keyword,
    int page,
    Map<String, String> filters,
  ) => FetchConfig(
        url: '$_api/v1/search/illust',
        queryParameters: {
          'word': keyword.trim(),
          'search_target': filters['target'] ?? 'partial_match_for_tags',
          'sort': filters['sort'] ?? 'date_desc',
          'filter': 'for_android',
          'offset': (page - 1) * 30,
        },
      );

  @override
  List<MangaSummary> parseSearch(dynamic response) => _parseIllustList(response);

  @override
  FetchConfig prepareMangaInfoFetch(String mangaId) => FetchConfig(
        url: '$_api/v1/illust/detail',
        queryParameters: {'illust_id': mangaId},
      );

  @override
  MangaDetail parseMangaInfo(dynamic response, String mangaId) {
    final root = _asMap(response);
    final illust = root['illust'] is Map
        ? Map<String, dynamic>.from(root['illust'] as Map)
        : root;
    final images = _imagesForIllust(illust, mangaId);
    final user = illust['user'] is Map
        ? Map<String, dynamic>.from(illust['user'] as Map)
        : <String, dynamic>{};
    final tags = _tagNames(illust['tags']);
    final title = _string(illust['title']);
    return MangaDetail(
      id: mangaId,
      sourceId: sourceId,
      title: title.isEmpty ? 'Pixiv #$mangaId' : title,
      coverUrl: _coverUrl(illust),
      description: _string(illust['caption']),
      author: _string(user['name']),
      tags: tags,
      status: MangaStatus.completed,
      updateTime: _string(illust['create_date']),
      publishedAt: _string(illust['create_date']),
      viewCount: _int(illust['total_view']),
      likeCount: _int(illust['total_bookmarks']),
      favoriteCount: _int(illust['total_bookmarks']),
      workType: WorkType.illustration,
      sourceUrl: '$_web/artworks/$mangaId',
      chapters: [
        ChapterItem(
          id: 'artwork',
          mangaId: mangaId,
          title: images.length > 1 ? '浏览 ${images.length} 张图片' : '查看原图',
        ),
      ],
      artworkImages: images,
    );
  }

  @override
  FetchConfig? prepareChapterListFetch(String mangaId, int page) => null;

  @override
  ChapterListResult parseChapterList(dynamic response, String mangaId) =>
      ChapterListResult(chapters: [
        ChapterItem(id: 'artwork', mangaId: mangaId, title: '浏览插画'),
      ]);

  @override
  FetchConfig prepareChapterFetch(
    String mangaId,
    String chapterId,
    int page, {
    dynamic extra,
  }) => prepareMangaInfoFetch(mangaId);

  @override
  ChapterResult parseChapter(
    dynamic response,
    String mangaId,
    String chapterId,
    int page,
  ) {
    final root = _asMap(response);
    final illust = root['illust'] is Map
        ? Map<String, dynamic>.from(root['illust'] as Map)
        : root;
    final images = _imagesForIllust(illust, mangaId);
    if (images.isEmpty) throw FormatException('Pixiv $mangaId 没有可访问的图片');
    return ChapterResult(
      chapter: Chapter(
        id: chapterId,
        mangaId: mangaId,
        title: 'Pixiv 原图',
        headers: _imageHeaders,
        images: images.map((image) => ChapterImage(
          url: image.imageUrl,
          headers: image.headers,
        )).toList(),
      ),
    );
  }

  @override
  String? getChapterWebUrl(String mangaId, String chapterId) =>
      '$_web/artworks/$mangaId';

  List<MangaSummary> _parseIllustList(dynamic response) {
    final root = _asMap(response);
    final values = root['illusts'] ?? root['ranking'];
    if (values is! List) return const [];
    return values.whereType<Map>().map((item) {
      final illust = Map<String, dynamic>.from(item);
      final user = illust['user'] is Map
          ? Map<String, dynamic>.from(illust['user'] as Map)
          : <String, dynamic>{};
      final id = _string(illust['id']);
      final count = _int(illust['page_count']) ?? 1;
      return MangaSummary(
        id: id,
        sourceId: sourceId,
        title: _string(illust['title']).isEmpty ? 'Pixiv #$id' : _string(illust['title']),
        coverUrl: _coverUrl(illust),
        author: _string(user['name']),
        headers: _imageHeaders,
        chapterCount: count,
        updateTime: _string(illust['create_date']),
        publishedAt: _string(illust['create_date']),
        viewCount: _int(illust['total_view']),
        likeCount: _int(illust['total_bookmarks']),
        favoriteCount: _int(illust['total_bookmarks']),
        description: _string(illust['caption']),
        workType: WorkType.illustration,
        sourceUrl: '$_web/artworks/$id',
        tags: _tagNames(illust['tags']),
      );
    }).where((item) => item.id.isNotEmpty && item.coverUrl.isNotEmpty).toList();
  }

  List<ArtworkImage> _imagesForIllust(Map<String, dynamic> illust, String id) {
    final results = <ArtworkImage>[];
    final pages = illust['meta_pages'];
    if (pages is List && pages.isNotEmpty) {
      for (var i = 0; i < pages.length; i++) {
        final page = pages[i];
        if (page is! Map) continue;
        final urls = page['image_urls'] is Map
            ? Map<String, dynamic>.from(page['image_urls'] as Map)
            : <String, dynamic>{};
        final original = _string(urls['original']).isNotEmpty
            ? _string(urls['original'])
            : _string(urls['large']);
        if (original.isEmpty) continue;
        results.add(ArtworkImage(
          id: '$id-$i',
          imageUrl: original,
          previewUrl: _string(urls['medium']).isEmpty ? null : _string(urls['medium']),
          headers: _imageHeaders,
          index: i,
          mimeType: _mimeFromUrl(original),
        ));
      }
    }
    if (results.isEmpty) {
      final single = illust['meta_single_page'] is Map
          ? Map<String, dynamic>.from(illust['meta_single_page'] as Map)
          : <String, dynamic>{};
      final urls = illust['image_urls'] is Map
          ? Map<String, dynamic>.from(illust['image_urls'] as Map)
          : <String, dynamic>{};
      final original = _string(single['original_image_url']).isNotEmpty
          ? _string(single['original_image_url'])
          : (_string(urls['large']).isNotEmpty ? _string(urls['large']) : _string(urls['medium']));
      if (original.isNotEmpty) {
        results.add(ArtworkImage(
          id: id,
          imageUrl: original,
          previewUrl: _string(urls['medium']).isEmpty ? null : _string(urls['medium']),
          headers: _imageHeaders,
          mimeType: _mimeFromUrl(original),
        ));
      }
    }
    return results;
  }

  String _coverUrl(Map<String, dynamic> illust) {
    final urls = illust['image_urls'] is Map
        ? Map<String, dynamic>.from(illust['image_urls'] as Map)
        : <String, dynamic>{};
    return _string(urls['square_medium']).isNotEmpty
        ? _string(urls['square_medium'])
        : (_string(urls['medium']).isNotEmpty ? _string(urls['medium']) : _string(urls['large']));
  }

  List<String> _tagNames(dynamic raw) {
    if (raw is! List) return const [];
    return raw.map((item) {
      if (item is Map) return _string(item['name']);
      return '';
    }).where((name) => name.isNotEmpty).toList();
  }

  Map<String, dynamic> _asMap(dynamic response) {
    if (response is Map) return Map<String, dynamic>.from(response);
    if (response is String) return Map<String, dynamic>.from(jsonDecode(response) as Map);
    return <String, dynamic>{};
  }

  static const Map<String, String> _imageHeaders = {
    'Referer': 'https://www.pixiv.net/',
    'User-Agent': 'PixivAndroidApp/5.0.166 (Android 12; IllustrationHub)',
  };

  String _string(dynamic value) => value?.toString() ?? '';
  int? _int(dynamic value) => value is num ? value.toInt() : int.tryParse('$value');
  String? _mimeFromUrl(String url) {
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    if (path.endsWith('.png')) return 'image/png';
    if (path.endsWith('.webp')) return 'image/webp';
    if (path.endsWith('.gif')) return 'image/gif';
    if (path.endsWith('.jpg') || path.endsWith('.jpeg')) return 'image/jpeg';
    return null;
  }
}
