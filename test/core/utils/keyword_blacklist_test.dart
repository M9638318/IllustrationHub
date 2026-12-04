import 'package:flutter_test/flutter_test.dart';
import 'package:comic_reader/core/utils/keyword_blacklist.dart';
import 'package:comic_reader/domain/entities/manga.dart';

MangaSummary sample({
  String title = 'A sample manga',
  String author = 'Artist One',
  List<String> altTitles = const [],
  String? latestChapter,
  String? description,
}) => MangaSummary(
      id: '1',
      sourceId: 'test',
      title: title,
      coverUrl: '',
      author: author,
      altTitles: altTitles,
      latestChapter: latestChapter,
      description: description,
    );

void main() {
  group('KeywordBlacklist', () {
    test('normalizes comma/newline separated terms and removes duplicates', () {
      expect(
        KeywordBlacklist.normalize([' Foo, bar\nFOO； baz ']),
        ['Foo', 'bar', 'baz'],
      );
    });

    test('matches title case-insensitively', () {
      expect(
        KeywordBlacklist.shouldHide(sample(title: 'Blue Archive'), ['archive']),
        isTrue,
      );
    });

    test('matches author, alternative title, chapter and description', () {
      expect(KeywordBlacklist.shouldHide(sample(author: 'Blocked Artist'), ['blocked']), isTrue);
      expect(KeywordBlacklist.shouldHide(sample(altTitles: ['Hidden Name']), ['hidden']), isTrue);
      expect(KeywordBlacklist.shouldHide(sample(latestChapter: 'Spoiler ending'), ['spoiler']), isTrue);
      expect(KeywordBlacklist.shouldHide(sample(description: 'Contains secret tag'), ['secret']), isTrue);
    });

    test('filters only matched works and leaves list unchanged for empty terms', () {
      final visible = sample(title: 'Visible');
      final hidden = sample(title: 'Blocked title');
      expect(KeywordBlacklist.filter([visible, hidden], ['blocked']), [visible]);
      expect(KeywordBlacklist.filter([visible, hidden], []), [visible, hidden]);
    });
  });
}
