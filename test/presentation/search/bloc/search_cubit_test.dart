import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:comic_reader/core/models/fetch_config.dart';
import 'package:comic_reader/data/sources/manga_source.dart';
import 'package:comic_reader/data/sources/source_registry.dart';
import 'package:comic_reader/data/local/settings_store.dart';
import 'package:comic_reader/domain/entities/entities.dart';
import 'package:comic_reader/domain/repositories/manga_repository.dart';
import 'package:comic_reader/presentation/search/bloc/search_cubit.dart';
import 'package:comic_reader/presentation/search/bloc/search_state.dart';
import 'package:comic_reader/presentation/search/bloc/search_filters.dart';

class MockMangaRepository extends Mock implements MangaRepository {}

class MockSettingsStore extends Mock implements SettingsStore {}

/// Minimal source used only for its identity metadata in the registry.
/// The cubit never calls prepare*/parse* on it (the repository is mocked),
/// so those throw.
class _FakeSource extends MangaSource {
  _FakeSource({
    required this.fakeId,
    this.fakeIsAdult = false,
    this.fakeFirstPage = 1,
    this.fakeWorkTypes,
    this.fakeTagSearchMode = DetailTagSearchMode.perTagIntersection,
    this.fakeTagSearchFilters = const {},
    this.fakeNativeTagTerms = const {},
  });

  final String fakeId;
  final bool fakeIsAdult;
  final int fakeFirstPage;
  final Set<WorkType>? fakeWorkTypes;
  final DetailTagSearchMode fakeTagSearchMode;
  final Map<String, String> fakeTagSearchFilters;
  final Map<String, String> fakeNativeTagTerms;

  @override
  DetailTagSearchMode get detailTagSearchMode => fakeTagSearchMode;
  @override
  String? detailTagQueryTerm(String tag) => fakeNativeTagTerms[tag];
  @override
  Map<String, String> get detailTagSearchFilters => fakeTagSearchFilters;
  @override
  String get id => fakeId;
  @override
  String get name => 'Source $fakeId';
  @override
  String get shortName => fakeId;
  @override
  String? get description => 'fake $fakeId';
  @override
  double get score => 1.0;
  @override
  String? get href => 'https://$fakeId.test';
  @override
  bool get isAdult => fakeIsAdult;
  @override
  int get firstPage => fakeFirstPage;
  @override
  Set<WorkType> get supportedWorkTypes =>
      fakeWorkTypes ?? const {WorkType.manga};

  @override
  FetchConfig prepareSearchFetch(
          String keyword, int page, Map<String, String> filters) =>
      throw UnimplementedError();
  @override
  List<MangaSummary> parseSearch(dynamic response) =>
      throw UnimplementedError();
  @override
  FetchConfig prepareDiscoveryFetch(int page, Map<String, String> filters) =>
      throw UnimplementedError();
  @override
  List<MangaSummary> parseDiscovery(dynamic response) =>
      throw UnimplementedError();
  @override
  FetchConfig prepareMangaInfoFetch(String mangaId) =>
      throw UnimplementedError();
  @override
  MangaDetail parseMangaInfo(dynamic response, String mangaId) =>
      throw UnimplementedError();
  @override
  FetchConfig? prepareChapterListFetch(String mangaId, int page) =>
      throw UnimplementedError();
  @override
  ChapterListResult parseChapterList(dynamic response, String mangaId) =>
      throw UnimplementedError();
  @override
  FetchConfig prepareChapterFetch(String mangaId, String chapterId, int page,
          {dynamic extra}) =>
      throw UnimplementedError();
  @override
  ChapterResult parseChapter(
          dynamic response, String mangaId, String chapterId, int page) =>
      throw UnimplementedError();
}

MangaSummary _summary(String id, String sourceId, String title,
        {String author = '', WorkType workType = WorkType.manga,
        List<String> tags = const []}) =>
    MangaSummary(
      id: id,
      sourceId: sourceId,
      title: title,
      coverUrl: 'https://$sourceId.test/$id.jpg',
      author: author,
      workType: workType,
      tags: tags,
    );

void main() {
  late MockMangaRepository repo;
  late SourceRegistry registry;

  setUp(() {
    repo = MockMangaRepository();
    registry = SourceRegistry();
  });

  SearchCubit buildCubit() =>
      SearchCubit(repository: repo, registry: registry);

  group('keyword blacklist', () {
    test('hides blocked result metadata in single-source search', () async {
      registry.register(_FakeSource(fakeId: 'a'));
      when(() => repo.searchManga('a', 'q', 1, {})).thenAnswer(
        (_) async => [
          _summary('visible', 'a', 'Visible title'),
          _summary('hidden', 'a', 'Contains Spoiler keyword'),
        ],
      );
      final settingsStore = MockSettingsStore();
      when(() => settingsStore.load()).thenAnswer(
        (_) async => const AppSettings(keywordBlacklist: ['spoiler']),
      );

      final cubit = SearchCubit(
        repository: repo,
        registry: registry,
        settingsStore: settingsStore,
      );
      cubit.init('a');
      await cubit.search('q');

      expect(cubit.state.results.map((m) => m.id), ['visible']);
      expect(cubit.state.hasMore, isTrue);
    });
  });

  group('advanced search filters', () {
    test('filters source results by tags and author after parsing', () async {
      registry.register(_FakeSource(fakeId: 'a'));
      when(() => repo.searchManga('a', 'q', 1, {})).thenAnswer(
        (_) async => [
          _summary('match', 'a', 'Match', author: 'Alice', tags: ['白髪', '猫耳']),
          _summary('wrong-author', 'a', 'Wrong author', author: 'Bob', tags: ['white_hair', 'cat_ears']),
          _summary('wrong-tag', 'a', 'Wrong tag', author: 'Alice', tags: ['black_hair']),
        ],
      );
      final cubit = buildCubit()..init('a');
      await cubit.search('q');
      await cubit.setFilters(const SearchFilters(
        requiredTagsText: 'white hair, cat ears',
        authorQuery: 'alice',
      ));

      expect(cubit.state.results.map((work) => work.id), ['match']);
    });

    test('aggregate illustration filter only queries compatible sources', () async {
      registry.register(_FakeSource(fakeId: 'manga-source'));
      registry.register(_FakeSource(
        fakeId: 'art-source',
        fakeWorkTypes: const {WorkType.illustration},
      ));
      when(() => repo.searchManga('art-source', 'q', 1, {})).thenAnswer(
        (_) async => [
          _summary('art-1', 'art-source', 'Artwork', workType: WorkType.illustration),
        ],
      );

      final cubit = buildCubit();
      await cubit.setFilters(
        const SearchFilters(workType: WorkTypeFilter.illustration),
      );
      await cubit.searchAll('q');

      expect(cubit.state.slices.keys, ['art-source']);
      verify(() => repo.searchManga('art-source', 'q', 1, {})).called(1);
      verifyNever(() => repo.searchManga('manga-source', 'q', 1, {}));
    });
  });

  group('tag-driven global search', () {
    test('intersects independent tag searches for strict AND', () async {
      registry.register(_FakeSource(fakeId: 'source-a'));
      registry.register(_FakeSource(fakeId: 'source-b'));
      when(() => repo.searchManga('source-a', '白发', 1, {})).thenAnswer(
        (_) async => [
          _summary('both', 'source-a', 'Both tags'),
          _summary('only-hair', 'source-a', 'Only hair'),
        ],
      );
      when(() => repo.searchManga('source-a', '猫耳', 1, {})).thenAnswer(
        (_) async => [
          _summary('both', 'source-a', 'Both tags'),
          _summary('only-ears', 'source-a', 'Only ears'),
        ],
      );
      when(() => repo.searchManga('source-b', '白发', 1, {})).thenAnswer(
        (_) async => [_summary('both-2', 'source-b', 'Both tags')],
      );
      when(() => repo.searchManga('source-b', '猫耳', 1, {})).thenAnswer(
        (_) async => [_summary('both-2', 'source-b', 'Both tags')],
      );

      final cubit = buildCubit();
      await cubit.searchByTags(['white hair', 'cat ears', 'white hair']);

      expect(cubit.state.keyword, '白发, 猫耳');
      expect(cubit.state.aggregateMode, isTrue);
      expect(cubit.state.filters.requiredTags, ['白发', '猫耳']);
      // Summary tags are intentionally empty in this fixture. AND is proven
      // by intersecting the per-tag source result IDs rather than requiring
      // incomplete summary metadata.
      expect(cubit.state.slices['source-a']!.results.map((work) => work.id), ['both']);
      expect(cubit.state.slices['source-b']!.results.map((work) => work.id), ['both-2']);
      verify(() => repo.searchManga('source-a', '白发', 1, {})).called(1);
      verify(() => repo.searchManga('source-a', '猫耳', 1, {})).called(1);
      verify(() => repo.searchManga('source-b', '白发', 1, {})).called(1);
      verify(() => repo.searchManga('source-b', '猫耳', 1, {})).called(1);
    });
  });



  group('source-specific tag search configuration', () {

    test('uses one combined expression for a native-AND source', () async {
      registry.register(_FakeSource(
        fakeId: 'native-and',
        fakeTagSearchMode: DetailTagSearchMode.nativeAnd,
        fakeTagSearchFilters: const {'target': 'tags'},
      ));
      when(() => repo.searchManga(
            'native-and',
            '日常 搞笑',
            1,
            const {'target': 'tags'},
          )).thenAnswer((_) async => [_summary('and-result', 'native-and', 'AND')]);

      final cubit = buildCubit();
      await cubit.searchByTags(['日常', '搞笑']);

      expect(cubit.state.slices['native-and']!.results.single.id, 'and-result');
      verify(() => repo.searchManga(
            'native-and', '日常 搞笑', 1, const {'target': 'tags'})).called(1);
    });

    test('maps Chinese detail tags to the source-native query terms', () async {
      registry.register(_FakeSource(
        fakeId: 'english-tag-source',
        fakeTagSearchMode: DetailTagSearchMode.perTagIntersection,
        fakeNativeTagTerms: const {
          '日常': 'slice of life',
          '搞笑': 'comedy',
        },
      ));
      when(() => repo.searchManga('english-tag-source', 'slice of life', 1, {}))
          .thenAnswer((_) async => [_summary('match', 'english-tag-source', 'Match')]);
      when(() => repo.searchManga('english-tag-source', 'comedy', 1, {}))
          .thenAnswer((_) async => [_summary('match', 'english-tag-source', 'Match')]);

      final cubit = buildCubit();
      await cubit.searchByTags(['日常', '搞笑']);

      expect(cubit.state.slices['english-tag-source']!.results.single.id, 'match');
      verify(() => repo.searchManga('english-tag-source', 'slice of life', 1, {})).called(1);
      verify(() => repo.searchManga('english-tag-source', 'comedy', 1, {})).called(1);
    });

    test('passes a source tag-field selector to its search adapter', () async {
      registry.register(_FakeSource(
        fakeId: 'tag-field-source',
        fakeTagSearchMode: DetailTagSearchMode.perTagIntersection,
        fakeTagSearchFilters: const {'field': 'tags'},
      ));
      when(() => repo.searchManga(
            'tag-field-source',
            '日常',
            1,
            const {'field': 'tags'},
          )).thenAnswer((_) async => [_summary('a', 'tag-field-source', 'A')]);
      when(() => repo.searchManga(
            'tag-field-source',
            '搞笑',
            1,
            const {'field': 'tags'},
          )).thenAnswer((_) async => [_summary('a', 'tag-field-source', 'A')]);

      final cubit = buildCubit();
      await cubit.searchByTags(['日常', '搞笑']);

      expect(cubit.state.slices['tag-field-source']!.results.single.id, 'a');
      verify(() => repo.searchManga(
            'tag-field-source', '日常', 1, const {'field': 'tags'})).called(1);
      verify(() => repo.searchManga(
            'tag-field-source', '搞笑', 1, const {'field': 'tags'})).called(1);
    });
  });

  group('unsupported tag-search sources', () {
    test('does not send tag chips to a title-only source', () async {
      registry.register(_FakeSource(
        fakeId: 'title-only',
        fakeTagSearchMode: DetailTagSearchMode.unsupported,
      ));

      final cubit = buildCubit();
      await cubit.searchByTags(['日常', '搞笑']);

      final slice = cubit.state.slices['title-only']!;
      expect(slice.status, SearchStatus.unsupported);
      expect(slice.errorMessage, contains('不支持按作品标签检索'));
      verifyNever(() => repo.searchManga(any(), any(), any(), any()));
    });
  });

  group('single-tag detail search', () {
    test('keeps results when search summaries omit tags', () async {
      registry.register(_FakeSource(fakeId: 'manga-source'));
      const query = '白发';
      when(() => repo.searchManga('manga-source', query, 1, {})).thenAnswer(
        (_) async => [
          // Some sources return only title/cover/author in search summaries;
          // their detail endpoint may expose tags later.
          _summary('result-without-summary-tags', 'manga-source', '匹配作品'),
        ],
      );

      final cubit = buildCubit();
      await cubit.searchByTags([query]);

      expect(cubit.state.keyword, query);
      expect(cubit.state.filters.requiredTags, isEmpty);
      expect(
        cubit.state.slices['manga-source']!.results.map((work) => work.id),
        ['result-without-summary-tags'],
      );
      verify(() => repo.searchManga('manga-source', query, 1, {})).called(1);
    });
  });

  group('Chinese tag query policy', () {
    test('preserves unknown source tag wording when no Chinese mapping exists', () async {
      registry.register(_FakeSource(fakeId: 'source-a'));
      const query = '罕见作品标签';
      when(() => repo.searchManga('source-a', query, 1, {}))
          .thenAnswer((_) async => [_summary('1', 'source-a', '作品')]);

      final cubit = buildCubit();
      await cubit.searchByTags([query]);

      expect(cubit.state.keyword, query);
      verify(() => repo.searchManga('source-a', query, 1, {})).called(1);
    });
  });

  group('searchAll fan-out', () {
    test('empty keyword is a no-op', () async {
      registry.register(_FakeSource(fakeId: 'a'));
      final cubit = buildCubit();
      await cubit.searchAll('   ');
      expect(cubit.state.status, SearchStatus.initial);
      expect(cubit.state.slices, isEmpty);
      verifyNever(() => repo.searchManga(any(), any(), any(), any()));
    });

    test('errors when there are no enabled sources', () async {
      final cubit = buildCubit();
      await cubit.searchAll('naruto');
      expect(cubit.state.status, SearchStatus.error);
      expect(cubit.state.aggregateMode, isTrue);
      expect(cubit.state.slices, isEmpty);
    });

    test('fans out to every enabled source and populates a slice each',
        () async {
      registry.register(_FakeSource(fakeId: 'a'));
      registry.register(_FakeSource(fakeId: 'b'));
      when(() => repo.searchManga('a', 'q', 1, {}))
          .thenAnswer((_) async => [_summary('a1', 'a', 'Alpha')]);
      when(() => repo.searchManga('b', 'q', 1, {}))
          .thenAnswer((_) async => [_summary('b1', 'b', 'Beta')]);

      final cubit = buildCubit();
      await cubit.searchAll('q');

      expect(cubit.state.aggregateMode, isTrue);
      expect(cubit.state.status, SearchStatus.loaded);
      expect(cubit.state.slices.keys, containsAll(<String>['a', 'b']));
      expect(cubit.state.slices['a']!.status, SearchStatus.loaded);
      expect(cubit.state.slices['a']!.results.single.id, 'a1');
      expect(cubit.state.slices['b']!.results.single.id, 'b1');
      verify(() => repo.searchManga('a', 'q', 1, {})).called(1);
      verify(() => repo.searchManga('b', 'q', 1, {})).called(1);
    });

    test('respects per-source firstPage', () async {
      registry.register(_FakeSource(fakeId: 'a', fakeFirstPage: 0));
      when(() => repo.searchManga('a', 'q', 0, {}))
          .thenAnswer((_) async => [_summary('a1', 'a', 'Alpha')]);

      final cubit = buildCubit();
      await cubit.searchAll('q');

      expect(cubit.state.slices['a']!.currentPage, 0);
      verify(() => repo.searchManga('a', 'q', 0, {})).called(1);
    });
  });

  group('single-source failure does not block others', () {
    test('one source throwing marks only its slice as error', () async {
      registry.register(_FakeSource(fakeId: 'a'));
      registry.register(_FakeSource(fakeId: 'b'));
      when(() => repo.searchManga('a', 'q', 1, {}))
          .thenThrow(Exception('boom'));
      when(() => repo.searchManga('b', 'q', 1, {}))
          .thenAnswer((_) async => [_summary('b1', 'b', 'Beta')]);

      final cubit = buildCubit();
      await cubit.searchAll('q');

      // Overall still settles as loaded.
      expect(cubit.state.status, SearchStatus.loaded);
      expect(cubit.state.slices['a']!.status, SearchStatus.error);
      expect(cubit.state.slices['a']!.errorMessage, contains('boom'));
      expect(cubit.state.slices['a']!.hasMore, isFalse);
      // The healthy source is unaffected.
      expect(cubit.state.slices['b']!.status, SearchStatus.loaded);
      expect(cubit.state.slices['b']!.results.single.id, 'b1');
    });

    test('retrySource re-runs a failed slice', () async {
      registry.register(_FakeSource(fakeId: 'a'));
      var call = 0;
      when(() => repo.searchManga('a', 'q', 1, {})).thenAnswer((_) async {
        call++;
        if (call == 1) throw Exception('boom');
        return [_summary('a1', 'a', 'Alpha')];
      });

      final cubit = buildCubit();
      await cubit.searchAll('q');
      expect(cubit.state.slices['a']!.status, SearchStatus.error);

      await cubit.retrySource('a');
      expect(cubit.state.slices['a']!.status, SearchStatus.loaded);
      expect(cubit.state.slices['a']!.results.single.id, 'a1');
      expect(cubit.state.slices['a']!.errorMessage, isNull);
    });
  });

  group('dedupedAggregatedResults', () {
    test('collapses same work surfaced by multiple sources', () async {
      registry.register(_FakeSource(fakeId: 'a'));
      registry.register(_FakeSource(fakeId: 'b'));
      // Same normalized title (full-width vs half-width + case) across sources.
      when(() => repo.searchManga('a', 'q', 1, {})).thenAnswer(
          (_) async => [_summary('a1', 'a', 'ＯＮＥ ＰＩＥＣＥ')]);
      when(() => repo.searchManga('b', 'q', 1, {}))
          .thenAnswer((_) async => [_summary('b1', 'b', 'one piece')]);

      final cubit = buildCubit();
      await cubit.searchAll('q');

      final deduped = cubit.dedupedAggregatedResults;
      expect(deduped, hasLength(1));
      // First source in enabled order (a) wins.
      expect(deduped.single.sourceId, 'a');
    });

    test('keeps distinct works from different sources', () async {
      registry.register(_FakeSource(fakeId: 'a'));
      registry.register(_FakeSource(fakeId: 'b'));
      when(() => repo.searchManga('a', 'q', 1, {}))
          .thenAnswer((_) async => [_summary('a1', 'a', 'Alpha')]);
      when(() => repo.searchManga('b', 'q', 1, {}))
          .thenAnswer((_) async => [_summary('b1', 'b', 'Beta')]);

      final cubit = buildCubit();
      await cubit.searchAll('q');

      expect(cubit.dedupedAggregatedResults, hasLength(2));
    });

    test('same title manga and illustration remain separate', () async {
      registry.register(_FakeSource(fakeId: 'manga'));
      registry.register(_FakeSource(fakeId: 'art'));
      when(() => repo.searchManga('manga', 'q', 1, {})).thenAnswer(
        (_) async => [_summary('m1', 'manga', 'Same title', author: 'artist')],
      );
      when(() => repo.searchManga('art', 'q', 1, {})).thenAnswer(
        (_) async => [
          _summary('i1', 'art', 'Same title',
              author: 'artist', workType: WorkType.illustration),
        ],
      );

      final cubit = buildCubit();
      await cubit.searchAll('q');

      expect(cubit.dedupedAggregatedResults, hasLength(2));
    });

    test('same title but different author are NOT collapsed', () async {
      registry.register(_FakeSource(fakeId: 'a'));
      registry.register(_FakeSource(fakeId: 'b'));
      when(() => repo.searchManga('a', 'q', 1, {})).thenAnswer(
          (_) async => [_summary('a1', 'a', 'Title', author: 'Author X')]);
      when(() => repo.searchManga('b', 'q', 1, {})).thenAnswer(
          (_) async => [_summary('b1', 'b', 'Title', author: 'Author Y')]);

      final cubit = buildCubit();
      await cubit.searchAll('q');

      expect(cubit.dedupedAggregatedResults, hasLength(2));
    });
  });

  group('loadMoreSource', () {
    test('appends next page results for a single slice', () async {
      registry.register(_FakeSource(fakeId: 'a'));
      when(() => repo.searchManga('a', 'q', 1, {}))
          .thenAnswer((_) async => [_summary('a1', 'a', 'One')]);
      when(() => repo.searchManga('a', 'q', 2, {}))
          .thenAnswer((_) async => [_summary('a2', 'a', 'Two')]);

      final cubit = buildCubit();
      await cubit.searchAll('q');
      await cubit.loadMoreSource('a');

      final slice = cubit.state.slices['a']!;
      expect(slice.results.map((m) => m.id), ['a1', 'a2']);
      expect(slice.currentPage, 2);
      expect(slice.hasMore, isTrue);
    });

    test('duplicate next page stops pagination (hasMore=false)', () async {
      registry.register(_FakeSource(fakeId: 'a'));
      when(() => repo.searchManga('a', 'q', 1, {}))
          .thenAnswer((_) async => [_summary('a1', 'a', 'One')]);
      // Server returns the same item again → treated as no new content.
      when(() => repo.searchManga('a', 'q', 2, {}))
          .thenAnswer((_) async => [_summary('a1', 'a', 'One')]);

      final cubit = buildCubit();
      await cubit.searchAll('q');
      await cubit.loadMoreSource('a');

      final slice = cubit.state.slices['a']!;
      expect(slice.results, hasLength(1));
      expect(slice.hasMore, isFalse);
    });
  });

  group('adult gating via registry.enabled', () {
    test('adult source is excluded until unlocked', () async {
      registry.register(_FakeSource(fakeId: 'safe'));
      registry.register(_FakeSource(fakeId: 'adult', fakeIsAdult: true));
      when(() => repo.searchManga(any(), any(), any(), any()))
          .thenAnswer((_) async => const []);

      final cubit = buildCubit();
      await cubit.searchAll('q');

      // Locked: only the safe source gets a slice.
      expect(cubit.state.slices.keys, ['safe']);
      verifyNever(() => repo.searchManga('adult', any(), any(), any()));
    });

    test('adult source included once unlocked', () async {
      registry.register(_FakeSource(fakeId: 'safe'));
      registry.register(_FakeSource(fakeId: 'adult', fakeIsAdult: true));
      registry.setAdultUnlocked(true);
      when(() => repo.searchManga(any(), any(), any(), any()))
          .thenAnswer((_) async => const []);

      final cubit = buildCubit();
      await cubit.searchAll('q');

      expect(cubit.state.slices.keys, containsAll(<String>['safe', 'adult']));
    });
  });
}
