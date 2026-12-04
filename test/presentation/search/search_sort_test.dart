import 'package:flutter_test/flutter_test.dart';
import 'package:comic_reader/domain/entities/manga.dart';
import 'package:comic_reader/presentation/search/bloc/search_state.dart';

MangaSummary _item(
  String id, {
  int? views,
  int? likes,
  int? downloads,
  String? updateTime,
  String? publishedAt,
}) {
  return MangaSummary(
    id: id,
    sourceId: 'test',
    title: id,
    coverUrl: '',
    viewCount: views,
    likeCount: likes,
    downloadCount: downloads,
    updateTime: updateTime,
    publishedAt: publishedAt,
  );
}

void main() {
  group('sortMangaSummaries', () {
    final items = [
      _item('unknown'),
      _item('low', views: 10, likes: 2, downloads: 1, updateTime: '2024-01-01'),
      _item('high', views: 90, likes: 8, downloads: 7, updateTime: '2025-02-03'),
    ];

    test('preserves source order for relevance', () {
      expect(sortMangaSummaries(items, SearchSortMode.relevance).map((e) => e.id),
          ['unknown', 'low', 'high']);
    });

    test('sorts click counts descending and puts missing values last', () {
      expect(sortMangaSummaries(items, SearchSortMode.views).map((e) => e.id),
          ['high', 'low', 'unknown']);
    });

    test('sorts likes descending', () {
      expect(sortMangaSummaries(items, SearchSortMode.likes).map((e) => e.id),
          ['high', 'low', 'unknown']);
    });

    test('sorts download counts descending', () {
      expect(sortMangaSummaries(items, SearchSortMode.downloads).map((e) => e.id),
          ['high', 'low', 'unknown']);
    });

    test('sorts supported date formats newest first', () {
      expect(sortMangaSummaries(items, SearchSortMode.newest).map((e) => e.id),
          ['high', 'low', 'unknown']);
    });

    test('uses publishedAt when artwork has no updateTime', () {
      final artworkItems = [
        _item('older', publishedAt: '2025-01-01T00:00:00Z'),
        _item('newer', publishedAt: '2026-01-01T00:00:00Z'),
        _item('unknown'),
      ];
      expect(
        sortMangaSummaries(artworkItems, SearchSortMode.newest).map((e) => e.id),
        ['newer', 'older', 'unknown'],
      );
    });
  });
}

