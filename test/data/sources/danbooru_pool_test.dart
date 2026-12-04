import 'package:flutter_test/flutter_test.dart';
import 'package:comic_reader/data/sources/danbooru.dart';
import 'package:comic_reader/domain/entities/entities.dart';

void main() {
  late DanbooruSource source;

  setUp(() => source = DanbooruSource());

  test('pool search mode uses the Pools API and returns illustration albums', () {
    final request = source.prepareSearchFetch(
      'blue archive',
      1,
      {'content_type': 'pools'},
    );
    expect(request.url, 'https://danbooru.donmai.us/pools.json');

    final results = source.parseSearch([
      {
        'id': 77,
        'name': 'Blue Archive art set',
        'post_ids': [501, 502],
        'created_at': '2026-11-30T10:00:00Z',
        'updated_at': '2026-12-01T10:00:00Z',
      },
    ]);
    expect(results.single.id, 'pool_77');
    expect(results.single.workType, WorkType.illustration);
    expect(results.single.chapterCount, 2);
  });

  test('pool detail loads posts in pool order for gallery images', () {
    final detail = source.parseMangaInfo({
      'id': 77,
      'name': 'Two images',
      'post_ids': [502, 501],
      'created_at': '2026-11-30T10:00:00Z',
      'updated_at': '2026-12-01T10:00:00Z',
    }, 'pool_77');
    final request = source.prepareArtworkImagesFetch('pool_77', detail, page: 1);
    expect(request.queryParameters?['tags'], 'pool:77');
    expect(request.queryParameters?['limit'], 200);

    final images = source.parseArtworkImages([
      {
        'id': 501,
        'file_url': 'https://cdn.example/501.jpg',
        'preview_file_url': 'https://cdn.example/501-preview.jpg',
        'file_ext': 'jpg',
      },
      {
        'id': 502,
        'file_url': 'https://cdn.example/502.jpg',
        'preview_file_url': 'https://cdn.example/502-preview.jpg',
        'file_ext': 'jpg',
      },
    ], detail);

    expect(images.map((image) => image.id).toList(), ['502', '501']);
    expect(images.first.imageUrl, 'https://cdn.example/502.jpg');
  });
}
