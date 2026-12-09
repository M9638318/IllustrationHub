import 'package:flutter_test/flutter_test.dart';
import 'package:comic_reader/core/utils/tag_normalizer.dart';
import 'package:comic_reader/domain/entities/entities.dart';
import 'package:comic_reader/presentation/search/bloc/search_filters.dart';

MangaSummary _work({
  String id = '1',
  String author = 'Artist_One',
  WorkType workType = WorkType.illustration,
  List<String> tags = const ['white_hair', '制服', '猫耳'],
  String? publishedAt = '2026-03-14T10:00:00Z',
  String? updateTime,
}) => MangaSummary(
      id: id,
      sourceId: 'test',
      title: 'Sample work',
      coverUrl: '',
      author: author,
      workType: workType,
      tags: tags,
      publishedAt: publishedAt,
      updateTime: updateTime,
    );

void main() {
  tearDown(() {
    TagNormalizer.setCustomAliases({});
    TagNormalizer.clearDatabaseAliases();
  });

  group('TagNormalizer', () {
    test('maps common English, Japanese and Chinese aliases offline', () {
      expect(TagNormalizer.normalize('white hair'), '白发');
      expect(TagNormalizer.normalize('白髪'), '白发');
      expect(TagNormalizer.normalize('school_uniform'), '制服');
      expect(TagNormalizer.normalize('猫耳'), '猫耳');
    });

    test('splits a user-entered list and removes duplicates', () {
      expect(TagNormalizer.split('white hair, 白髪；制服'), ['白发', '制服']);
    });

    test('database dictionary can map large-source aliases without changing unknown tags', () {
      TagNormalizer.rememberDatabaseAliases({'長い髪': '长发', 'long hair': '长发'});
      expect(TagNormalizer.normalize('long hair'), '长发');
      expect(TagNormalizer.normalize('長い髪'), '长发');
    });

    test('keeps unknown tags instead of inventing a translation', () {
      expect(TagNormalizer.normalize('rare_source_tag'), 'rare_source_tag');
    });

    test('uses a Chinese canonical label when available and preserves unknown spelling', () {
      expect(TagNormalizer.canonicalOrOriginal('white hair'), '白发');
      expect(TagNormalizer.canonicalOrOriginal('白发'), '白发');
      expect(TagNormalizer.canonicalOrOriginal('unmapped source tag'), 'unmapped source tag');
    });
  });

  group('SearchFilters', () {
    test('requires all normalized include tags', () {
      final filters = SearchFilters(
        requiredTagsText: '白髪, school uniform',
      );
      expect(filters.matches(_work()), isTrue);
      expect(filters.matches(_work(tags: ['white_hair'])), isFalse);
    });

    test('multi-tag selection uses strict AND semantics', () {
      final filters = SearchFilters(requiredTagsText: '白髪, 猫耳, 制服');
      expect(filters.matches(_work(tags: ['white_hair', '猫耳', '制服'])), isTrue);
      expect(filters.matches(_work(tags: ['white_hair', '猫耳'])), isFalse);
      expect(filters.matches(_work(tags: ['制服', '猫耳'])), isFalse);
    });

    test('excludes a result matching any excluded tag', () {
      final filters = SearchFilters(excludedTagsText: '猫耳, 恐怖');
      expect(filters.matches(_work()), isFalse);
      expect(filters.matches(_work(tags: ['white_hair'])), isTrue);
    });

    test('matches author case-insensitively', () {
      final filters = SearchFilters(authorQuery: 'artist_one');
      expect(filters.matches(_work()), isTrue);
      expect(filters.matches(_work(author: 'another artist')), isFalse);
    });

    test('filters by content type', () {
      expect(
        const SearchFilters(workType: WorkTypeFilter.illustration)
            .matches(_work(workType: WorkType.illustration)),
        isTrue,
      );
      expect(
        const SearchFilters(workType: WorkTypeFilter.illustration)
            .matches(_work(workType: WorkType.manga)),
        isFalse,
      );
    });

    test('filters date range and rejects missing dates', () {
      final filters = SearchFilters(
        publishedFrom: DateTime(2026, 3, 1),
        publishedTo: DateTime(2026, 3, 31),
      );
      expect(filters.matches(_work()), isTrue);
      expect(filters.matches(_work(publishedAt: '2026-04-01')), isFalse);
      expect(filters.matches(_work(publishedAt: null, updateTime: null)), isFalse);
    });

    test('exposes raw multilingual tag input for dictionary lookup', () {
      final filters = SearchFilters(requiredTagsText: 'original character, 白髪');
      expect(filters.rawTagTokens, ['original character', '白髪']);
    });

    test('reports active filter count', () {
      const filters = SearchFilters(
        requiredTagsText: 'white hair',
        authorQuery: 'artist',
        workType: WorkTypeFilter.manga,
      );
      expect(filters.activeCount, 3);
      expect(filters.isEmpty, isFalse);
    });
  });
}
