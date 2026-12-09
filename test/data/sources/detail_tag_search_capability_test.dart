import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:comic_reader/data/auth/pixiv_auth_service.dart';
import 'package:comic_reader/data/sources/danbooru.dart';
import 'package:comic_reader/data/sources/ehentai.dart';
import 'package:comic_reader/data/sources/hitomi.dart';
import 'package:comic_reader/data/sources/jm_comic.dart';
import 'package:comic_reader/data/sources/manhuagui_mobile.dart';
import 'package:comic_reader/data/sources/manwaye.dart';
import 'package:comic_reader/data/sources/manga_source.dart';
import 'package:comic_reader/data/sources/nhentai.dart';
import 'package:comic_reader/data/sources/copy_manga.dart';
import 'package:comic_reader/data/sources/pixiv.dart';

class _MockPixivAuthService extends Mock implements PixivAuthService {}

void main() {
  group('detail tag-search source capabilities', () {
    test('Manwaye explicitly requests the tags field', () {
      final source = Manwaye();
      expect(source.detailTagSearchMode,
          DetailTagSearchMode.perTagIntersection);

      final config = source.prepareSearchFetch(
        '日常',
        1,
        source.detailTagSearchFilters,
      );
      expect(config.queryParameters?['tags'], '日常');
      expect(config.queryParameters?['keyword'], isNull);
    });

    test('Pixiv and Danbooru declare native tag-query support', () {
      final pixiv = PixivSource(authService: _MockPixivAuthService());
      expect(pixiv.detailTagSearchMode, DetailTagSearchMode.nativeAnd);
      final pixivConfig = pixiv.prepareSearchFetch(
        '白发 猫耳',
        1,
        pixiv.detailTagSearchFilters,
      );
      expect(pixivConfig.queryParameters?['search_target'],
          'partial_match_for_tags');
      expect(pixivConfig.queryParameters?['word'], '白发 猫耳');

      final danbooru = DanbooruSource();
      expect(danbooru.detailTagSearchMode, DetailTagSearchMode.nativeAnd);
      final danbooruConfig =
          danbooru.prepareSearchFetch('white_hair cat_ears', 1, const {});
      expect(danbooruConfig.queryParameters?['tags'],
          'white_hair cat_ears rating:g');
    });

    test('tag-index sources declare per-tag intersection', () {
      expect(JmComic().detailTagSearchMode,
          DetailTagSearchMode.perTagIntersection);
      expect(Hitomi().detailTagSearchMode,
          DetailTagSearchMode.perTagIntersection);
      expect(EHentai().detailTagSearchMode,
          DetailTagSearchMode.perTagIntersection);
      expect(NHentai().detailTagSearchMode,
          DetailTagSearchMode.perTagIntersection);
    });

    test('English-only tag indexes receive source-native tag syntax', () {
      final hitomi = Hitomi();
      expect(hitomi.supportsDetailTagSearchTerm('日常'), isTrue);
      expect(hitomi.detailTagQueryTerm('日常'), 'slice of life');
      expect(hitomi.detailTagQueryTerm('搞笑'), 'comedy');
      expect(hitomi.supportsDetailTagSearchTerm('未知标签'), isFalse);
      expect(
        hitomi.prepareSearchFetch('slice of life', 1, const {}).url,
        contains('/tag/slice of life-chinese.nozomi'),
      );

      final ehentai = EHentai();
      expect(ehentai.detailTagQueryTerm('日常'), 'misc:\"slice of life\"');
      expect(ehentai.detailTagQueryTerm('搞笑'), 'misc:comedy');
      expect(
        ehentai.prepareSearchFetch('misc:comedy', 0, const {})
            .queryParameters?['f_search'],
        'misc:comedy',
      );

      final nhentai = NHentai();
      expect(nhentai.detailTagQueryTerm('日常'), 'tag:\"slice of life\"');
      expect(nhentai.detailTagQueryTerm('搞笑'), 'tag:comedy');
      expect(
        nhentai.prepareSearchFetch('tag:comedy', 1, const {})
            .queryParameters?['q'],
        'tag:comedy',
      );
    });

    test('ManhuaGui and CopyManga use their actual category filters', () {
      final manhuagui = ManhuaGuiMobile();
      expect(manhuagui.detailTagSearchMode,
          DetailTagSearchMode.perTagIntersection);
      expect(manhuagui.supportsDetailTagSearchTerm('日常'), isTrue);
      expect(manhuagui.supportsDetailTagSearchTerm('搞笑'), isTrue);
      expect(manhuagui.supportsDetailTagSearchTerm('不存在的标签'), isFalse);
      final mhgConfig = manhuagui.prepareSearchFetch(
        '搞笑', 1, manhuagui.detailTagSearchFilters);
      expect(mhgConfig.url, 'https://m.manhuagui.com/list/gaoxiao/');

      final copy = CopyManga();
      expect(copy.detailTagSearchMode,
          DetailTagSearchMode.perTagIntersection);
      expect(copy.supportsDetailTagSearchTerm('日常'), isTrue);
      expect(copy.supportsDetailTagSearchTerm('搞笑'), isTrue);
      final copyConfig = copy.prepareSearchFetch(
        '搞笑', 1, copy.detailTagSearchFilters);
      expect(copyConfig.url, 'https://api.mangacopy.com/api/v3/comics');
      expect(copyConfig.queryParameters?['theme'], 'huanlexiang');
    });
  });
}
