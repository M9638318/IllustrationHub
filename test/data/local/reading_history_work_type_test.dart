import 'package:flutter_test/flutter_test.dart';
import 'package:comic_reader/data/local/reading_history_store.dart';
import 'package:comic_reader/domain/entities/work.dart';

void main() {
  test('legacy history records default to manga', () {
    final entry = HistoryEntry.fromJson({
      'sourceId': 'old',
      'mangaId': '1',
      'mangaTitle': 'Legacy title',
      'chapterId': 'c1',
      'chapterTitle': 'Chapter 1',
      'page': 5,
      'timestamp': '2025-01-01T00:00:00Z',
    });
    expect(entry.workType, WorkType.manga);
  });

  test('illustration history round-trips its type and page title', () {
    const entry = HistoryEntry(
      sourceId: 'pixiv',
      mangaId: '123',
      mangaTitle: 'Illustration set',
      coverUrl: 'https://example.com/cover.jpg',
      chapterId: 'artwork',
      chapterTitle: '第3张图片',
      page: 2,
      timestamp: '2026-12-05T00:00:00Z',
      workType: WorkType.illustration,
    );
    final decoded = HistoryEntry.fromJson(entry.toJson());
    expect(decoded.workType, WorkType.illustration);
    expect(decoded.page, 2);
    expect(decoded.chapterTitle, '第3张图片');
  });
}
