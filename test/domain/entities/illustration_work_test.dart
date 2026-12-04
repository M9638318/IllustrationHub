import 'package:flutter_test/flutter_test.dart';
import 'package:comic_reader/domain/entities/entities.dart';

void main() {
  group('ArtworkImage', () {
    test('round-trips source-independent image metadata', () {
      const image = ArtworkImage(
        id: 'page-2',
        imageUrl: 'https://cdn.example.com/original.png',
        previewUrl: 'https://cdn.example.com/preview.jpg',
        width: 2400,
        height: 3600,
        fileSize: 123456,
        mimeType: 'image/png',
        headers: {'Referer': 'https://example.com/'},
        index: 1,
      );

      final decoded = ArtworkImage.fromJson(image.toJson());
      expect(decoded, image);
      expect(decoded.width, 2400);
      expect(decoded.headers?['Referer'], 'https://example.com/');
    });
  });

  group('MangaSummary illustration compatibility', () {
    test('legacy JSON without workType remains a manga', () {
      final legacy = MangaSummary.fromJson({
        'id': 'comic-1',
        'sourceId': 'legacy-source',
        'title': 'Legacy title',
        'coverUrl': 'https://example.com/cover.jpg',
      });

      expect(legacy.workType, WorkType.manga);
    });

    test('serializes illustration type and common library metadata', () {
      const original = MangaSummary(
        id: 'illust-42',
        sourceId: 'pixiv',
        title: 'Blue sky',
        coverUrl: 'https://example.com/thumb.jpg',
        author: 'artist',
        workType: WorkType.illustration,
        sourceUrl: 'https://www.pixiv.net/artworks/42',
        publishedAt: '2026-01-02T03:04:05Z',
        tags: ['sky', 'blue'],
        favoriteCount: 23,
        likeCount: 17,
      );

      final decoded = MangaSummary.fromJson(original.toJson());
      expect(decoded, original);
      expect(decoded.workType, WorkType.illustration);
      expect(decoded.tags, ['sky', 'blue']);
      expect(decoded.favoriteCount, 23);
    });

    test('copyWith preserves illustration metadata', () {
      const original = MangaSummary(
        id: 'illust-1',
        sourceId: 'danbooru',
        title: 'Illustration',
        coverUrl: 'https://example.com/a.jpg',
        workType: WorkType.illustration,
        sourceUrl: 'https://danbooru.donmai.us/posts/1',
        tags: ['tag_a'],
      );

      final updated = original.copyWith(title: 'Updated');
      expect(updated.title, 'Updated');
      expect(updated.workType, WorkType.illustration);
      expect(updated.sourceUrl, original.sourceUrl);
      expect(updated.tags, original.tags);
    });
  });

  group('MangaDetail illustration metadata', () {
    test('converts artwork detail into a library summary', () {
      const detail = MangaDetail(
        id: 'post-8',
        sourceId: 'danbooru',
        title: 'A sample artwork',
        coverUrl: 'https://example.com/preview.jpg',
        author: 'artist_name',
        tags: ['blue_hair', 'solo'],
        workType: WorkType.illustration,
        sourceUrl: 'https://danbooru.donmai.us/posts/8',
        artworkImages: [
          ArtworkImage(
            id: '8',
            imageUrl: 'https://example.com/original.png',
            previewUrl: 'https://example.com/preview.jpg',
            width: 1200,
            height: 1800,
          ),
        ],
      );

      final summary = detail.toSummary();
      expect(summary.workType, WorkType.illustration);
      expect(summary.chapterCount, 1);
      expect(summary.tags, detail.tags);
      expect(summary.sourceUrl, detail.sourceUrl);
    });
  });

  group('WorkGroupMatcher content types', () {
    test('does not merge manga and illustration with the same title', () {
      const manga = MangaSummary(
        id: 'm1',
        sourceId: 'comic-source',
        title: 'Same title',
        coverUrl: 'manga-cover',
      );
      const illustration = MangaSummary(
        id: 'i1',
        sourceId: 'art-source',
        title: 'Same title',
        coverUrl: 'art-cover',
        workType: WorkType.illustration,
      );

      final groups = WorkGroupMatcher.group([manga, illustration]);
      expect(groups, hasLength(2));
      expect(groups.map((group) => group.workType).toSet(), {
        WorkType.manga,
        WorkType.illustration,
      });
    });

    test('matches illustrations across sources', () {
      const first = MangaSummary(
        id: 'pixiv-1',
        sourceId: 'pixiv',
        title: '同一作品',
        coverUrl: 'a',
        author: 'artist',
        workType: WorkType.illustration,
      );
      const second = MangaSummary(
        id: 'danbooru-2',
        sourceId: 'danbooru',
        title: '同一作品',
        coverUrl: 'b',
        author: 'artist',
        workType: WorkType.illustration,
      );

      final groups = WorkGroupMatcher.group([first, second]);
      expect(groups, hasLength(1));
      expect(groups.single.members, hasLength(2));
      expect(groups.single.workType, WorkType.illustration);
    });

    test('old saved groups default to manga', () {
      final group = WorkGroup.fromJson({
        'canonicalKey': 'legacy-key',
        'displayTitle': 'Legacy group',
        'members': [
          {'sourceId': 'old', 'mangaId': '1', 'title': 'Legacy group'}
        ],
      });

      expect(group.workType, WorkType.manga);
      expect(group.members.single.workType, WorkType.manga);
    });

    test('does not merge same-title works when known authors differ', () {
      const first = MangaSummary(
        id: 'p1', sourceId: 'pixiv', title: '同名作品', coverUrl: 'a',
        author: 'artist_a', workType: WorkType.illustration,
      );
      const second = MangaSummary(
        id: 'd1', sourceId: 'danbooru', title: '同名作品', coverUrl: 'b',
        author: 'artist_b', workType: WorkType.illustration,
      );
      expect(WorkGroupMatcher.group([first, second]), hasLength(2));
    });
  });
}
