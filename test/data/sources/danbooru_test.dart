import 'package:flutter_test/flutter_test.dart';
import 'package:comic_reader/core/models/fetch_config.dart';
import 'package:comic_reader/data/sources/danbooru.dart';
import 'package:comic_reader/data/sources/source_registry.dart';
import 'package:comic_reader/domain/entities/entities.dart';

void main() {
  const post = <String, dynamic>{
    'id': 123,
    'created_at': '2026-11-30T12:00:00.000Z',
    'updated_at': '2026-12-01T08:00:00.000Z',
    'file_url': 'https://cdn.example.com/original/sample.png',
    'large_file_url': 'https://cdn.example.com/large/sample.jpg',
    'preview_file_url': 'https://cdn.example.com/preview/sample.jpg',
    'file_ext': 'png',
    'file_size': 102400,
    'image_width': 1200,
    'image_height': 1800,
    'fav_count': 42,
    'score': 51,
    'tag_string': 'blue_hair solo smile',
    'tag_string_artist': 'sample_artist',
  };

  group('DanbooruSource', () {
    final source = DanbooruSource();

    test('declares illustration content type and adult gate', () {
      expect(source.supportedWorkTypes, {WorkType.illustration});
      expect(source.isAdult, isTrue);
    });

    test('identifies the API client with configured Danbooru user ID', () {
      expect(source.defaultHeaders['User-Agent'], contains('IllustrationHub/1.4.1'));
      source.syncExtraData({'danbooruUserId': '123456'});
      expect(source.defaultHeaders['User-Agent'],
          'IllustrationHub/1.4.1 (user #123456)');
      expect(source.userAgent, 'IllustrationHub/1.4.1 (user #123456)');
      // A generic browser UA captured by the verification WebView must not
      // replace Danbooru's API client identification header.
      source.syncExtraData({
        'userAgent': 'Mozilla/5.0 (Android) Chrome/120.0',
        'cookie': 'cf_clearance=test-value',
      });
      expect(source.defaultHeaders['User-Agent'],
          'IllustrationHub/1.4.1 (user #123456)');
      expect(source.extraHeaders['Cookie'], 'cf_clearance=test-value');
    });

    test('rejects malformed Danbooru user IDs and enables native WebView fetch', () {
      source.syncExtraData({'danbooruUserId': 'abc'});
      expect(source.danbooruUserId, isNull);
      expect(source.needsCloudflare, isTrue);
      expect(source.usesWebViewFetch, isTrue);
      expect(source.cloudflareUrl, 'https://danbooru.donmai.us');
    });

    test('registry can filter sources by supported work type', () {
      final registry = SourceRegistry()..register(source);
      registry.setAdultUnlocked(true);
      expect(registry.enabledForWorkType(WorkType.illustration), [source]);
      expect(registry.enabledForWorkType(WorkType.manga), isEmpty);
    });

    test('search request encodes tags, safe rating, page and limit', () {
      final config = source.prepareSearchFetch('blue_hair', 2, const {
        'rating': 'g',
        'order': 'order:favcount',
      });

      expect(config.url, 'https://danbooru.donmai.us/posts.json');
      expect(config.queryParameters?['tags'], 'blue_hair rating:g order:favcount');
      expect(config.queryParameters?['page'], 2);
      expect(config.queryParameters?['limit'], 30);
    });

    test('discovery defaults to safe ranked results', () {
      final config = source.prepareDiscoveryFetch(1, const {});
      expect(config.queryParameters?['tags'], 'rating:g order:rank');
    });

    test('parses post result as illustration summary with metrics', () {
      final results = source.parseSearch([post]);
      expect(results, hasLength(1));
      final summary = results.single;
      expect(summary.workType, WorkType.illustration);
      expect(summary.id, '123');
      expect(summary.author, 'sample_artist');
      expect(summary.likeCount, 42);
      expect(summary.favoriteCount, 42);
      expect(summary.coverUrl, 'https://cdn.example.com/preview/sample.jpg');
      expect(summary.sourceUrl, 'https://danbooru.donmai.us/posts/123');
      expect(summary.tags, ['blue_hair', 'solo', 'smile']);
    });

    test('parses details with original image metadata and reader entry', () {
      final detail = source.parseMangaInfo(post, '123');
      expect(detail.workType, WorkType.illustration);
      expect(detail.artworkImages, hasLength(1));
      expect(detail.artworkImages.single.imageUrl,
          'https://cdn.example.com/original/sample.png');
      expect(detail.artworkImages.single.width, 1200);
      expect(detail.chapters.single.id, 'artwork');
      expect(detail.sourceUrl, 'https://danbooru.donmai.us/posts/123');
    });

    test('chapter response is compatible with existing reader pipeline', () {
      final result = source.parseChapter(post, '123', 'artwork', 1);
      expect(result.chapter.images, hasLength(1));
      expect(result.chapter.images.single.url,
          'https://cdn.example.com/original/sample.png');
      expect(result.chapter.images.single.headers?['Referer'],
          'https://danbooru.donmai.us/');
    });

    test('accepts all rating filter without forcing a rating tag', () {
      final config = source.prepareSearchFetch('cat', 1, const {
        'rating': 'all',
      });
      expect(config.queryParameters?['tags'], 'cat');
    });

    test('uses GET config for read-only endpoints', () {
      expect(source.prepareMangaInfoFetch('123').method, HttpMethod.get);
    });
  });
}
