import 'package:flutter_test/flutter_test.dart';
import 'package:comic_reader/data/sources/bazuo.dart';
import 'package:comic_reader/data/sources/copy_manga.dart';
import 'package:comic_reader/data/sources/hitomi.dart';
import 'package:comic_reader/data/sources/manwaye.dart';
import 'package:comic_reader/data/sources/mmero.dart';
import 'package:comic_reader/data/sources/komiic.dart';
import 'package:comic_reader/data/sources/jm_comic.dart';
import 'package:comic_reader/data/sources/mangadex.dart';
import 'package:comic_reader/data/sources/nhentai.dart';

void main() {
  group('work share URLs', () {
    test('normal HTML detail pages use their public detail URL', () {
      expect(
        NHentai().getMangaWebUrl('123456'),
        'https://nhentai.to/g/123456/',
      );
    });

    test('MangaDex uses its browser title route, not the API endpoint', () {
      expect(
        MangaDexSource().getMangaWebUrl('01234567-abcd'),
        'https://mangadex.org/title/01234567-abcd',
      );
    });

    test('Hitomi uses the public gallery HTML route', () {
      expect(
        Hitomi().getMangaWebUrl('987654'),
        'https://hitomi.la/galleries/987654.html',
      );
    });

    test('CopyManga uses its public comic route', () {
      expect(
        CopyManga().getMangaWebUrl('zangsongdefulilian'),
        'https://www.mangacopy.com/comic/zangsongdefulilian',
      );
    });

    test('Manwaye uses its public comic route', () {
      expect(
        Manwaye().getMangaWebUrl('126496'),
        'https://manwari.cc/comic/126496',
      );
    });

    test('JMComic uses its public album route, not the mobile API endpoint', () {
      expect(
        JmComic().getMangaWebUrl('1044701'),
        'https://18comic.vip/album/1044701',
      );
    });

    test('API-only endpoints are not exposed as shareable work pages', () {
      expect(MmeroSource().getMangaWebUrl('123'), isNull);
      expect(Komiic().getMangaWebUrl('123'), isNull);
    });

    test('Bazuo safely encodes IDs in its public app route', () {
      expect(
        Bazuo().getMangaWebUrl('hanman-飞机杯女神连线中-414a40f0'),
        'https://manga.bazuo.link/manga-app/?comic=hanman-%E9%A3%9E%E6%9C%BA%E6%9D%AF%E5%A5%B3%E7%A5%9E%E8%BF%9E%E7%BA%BF%E4%B8%AD-414a40f0',
      );
    });
  });
}
