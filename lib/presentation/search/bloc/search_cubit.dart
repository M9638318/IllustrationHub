import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:dio/dio.dart';
import 'package:comic_reader/domain/entities/entities.dart';
import 'package:comic_reader/domain/repositories/manga_repository.dart';
import 'package:comic_reader/data/sources/source_registry.dart';
import 'package:comic_reader/data/sources/manga_source.dart';
import 'package:comic_reader/data/remote/cloudflare_interceptor.dart';
import 'package:comic_reader/data/local/work_group_store.dart';
import 'package:comic_reader/data/local/settings_store.dart';
import 'package:comic_reader/data/local/tag_dictionary_store.dart';
import 'package:comic_reader/core/utils/keyword_blacklist.dart';
import 'package:comic_reader/core/utils/tag_normalizer.dart';
import 'package:comic_reader/core/ai/ai_service.dart';
import 'search_state.dart';
import 'search_filters.dart';

class SearchCubit extends Cubit<SearchState> {
  final MangaRepository _repository;
  final SourceRegistry _registry;
  final AiService? _aiService;
  final WorkGroupStore? _workGroupStore;
  final SettingsStore? _settingsStore;
  final TagDictionaryStore? _tagDictionaryStore;
  final Set<String> _seenRawIds = {};
  final Map<String, Set<String>> _seenRawIdsBySource = {};

  /// Detail-page tags stay canonical Chinese in the UI. Only sources with a
  /// known native tag vocabulary (Pixiv / Danbooru) receive dictionary-mapped
  /// request terms; Chinese-language sources keep the Chinese spelling.
  bool _forceChineseTagQueries = false;
  List<String> _activeDetailTagTerms = const [];

  bool get _isDetailTagSearch => _forceChineseTagQueries;
  bool get _isMultiDetailTagSearch =>
      _isDetailTagSearch && _activeDetailTagTerms.length > 1;

  String _unsupportedTagSearchMessage(String sourceId) {
    final name = _registry.get(sourceId)?.name ?? sourceId;
    return '$name 暂不支持按作品标签检索，因此未纳入本次标签 AND 搜索；该来源的普通标题/关键词搜索不等同于标签搜索。';
  }

  /// Uses each source's explicitly declared tag-search capability. A normal
  /// title endpoint is never treated as a tag endpoint. Sources with native AND
  /// syntax get one combined request; sources whose tag index is searched one
  /// token at a time use ID intersection.
  Future<List<MangaSummary>> _fetchSourcePage(
      String sourceId, String keyword, int page) async {
    if (!_isDetailTagSearch) {
      final query = await _queryForSource(keyword, sourceId);
      return _repository.searchManga(sourceId, query, page, {});
    }

    final source = _registry.get(sourceId);
    final mode = source?.detailTagSearchMode ?? DetailTagSearchMode.unsupported;
    if (mode == DetailTagSearchMode.unsupported) {
      throw UnsupportedError(_unsupportedTagSearchMessage(sourceId));
    }
    final unsupportedTerms = _activeDetailTagTerms
        .where((term) => !(source?.supportsDetailTagSearchTerm(term) ?? false))
        .toList(growable: false);
    if (unsupportedTerms.isNotEmpty) {
      final name = source?.name ?? sourceId;
      throw UnsupportedError(
        '$name 不支持这些标签的题材检索：${unsupportedTerms.join('、')}。该来源仅支持其已配置的题材分类。',
      );
    }
    final requestFilters = source?.detailTagSearchFilters ?? const <String, String>{};

    if (mode == DetailTagSearchMode.nativeAnd) {
      final query = await _queryForSource(keyword, sourceId);
      return _repository.searchManga(sourceId, query, page, requestFilters);
    }

    List<MangaSummary>? intersection;
    for (final term in _activeDetailTagTerms) {
      final sourceNativeTerm = source?.detailTagQueryTerm(term);
      final query = sourceNativeTerm ?? await _queryForSource(term, sourceId);
      final results = await _repository.searchManga(
        sourceId,
        query,
        page,
        requestFilters,
      );
      if (intersection == null) {
        intersection = results;
      } else {
        final ids = results.map((work) => work.id).toSet();
        intersection = intersection
            .where((work) => ids.contains(work.id))
            .toList(growable: false);
      }
      if (intersection.isEmpty) break;
    }
    return intersection ?? const <MangaSummary>[];
  }

  SearchCubit({
    required MangaRepository repository,
    required SourceRegistry registry,
    AiService? aiService,
    WorkGroupStore? workGroupStore,
    SettingsStore? settingsStore,
    TagDictionaryStore? tagDictionaryStore,
  })  : _repository = repository,
        _registry = registry,
        _aiService = aiService,
        _workGroupStore = workGroupStore,
        _settingsStore = settingsStore,
        _tagDictionaryStore = tagDictionaryStore,
        super(const SearchState());

  void init([String? initialSourceId]) {
    final id = initialSourceId ?? _registry.defaultSource?.id ?? '';
    if (id.isNotEmpty) {
      emit(state.copyWith(sourceId: id));
    }
  }

  Future<List<MangaSummary>> _applyKeywordBlacklist(
      List<MangaSummary> results) async {
    final store = _settingsStore;
    if (store == null) return results;
    final blacklist = KeywordBlacklist.normalize(
      (await store.load()).keywordBlacklist,
    );
    return KeywordBlacklist.filter(results, blacklist);
  }

  void changeSource(String sourceId) {
    if (sourceId == state.sourceId) return;
    final source = _registry.get(sourceId);
    if (source == null) return;
    emit(state.copyWith(sourceId: sourceId, results: [], status: SearchStatus.initial));
    // Re-search if there's an existing keyword
    if (state.keyword.isNotEmpty) {
      search(state.keyword);
    }
  }

  SourceRegistry get registry => _registry;

  String _formatSearchError(Object error, {required String sourceId}) {
    final sourceName = _registry.get(sourceId)?.name ?? sourceId;
    final cause = error is DioException ? error.error : error;
    if (cause is CloudflareException ||
        error.toString().contains('CloudflareException')) {
      return '$sourceName 的请求被 Cloudflare 验证拦截。请点击“去验证”，在站点网页中完成验证后重试。';
    }
    return error.toString();
  }

  /// Whether AI-assisted search is available (service injected & configured).
  Future<bool> get aiAvailable async {
    final svc = _aiService;
    if (svc == null) return false;
    return svc.isUsable;
  }

  /// Toggle AI-assisted natural-language search on/off. Does not re-run the
  /// current query (the user resubmits explicitly).
  /// Change ordering locally without issuing another network request.
  void setSortMode(SearchSortMode mode) {
    if (mode == state.sortMode) return;
    emit(state.copyWith(sortMode: mode));
  }

  /// Apply shared advanced filters and rerun the current query so previously
  /// filtered-out results can reappear when a constraint is removed.
  Future<void> setFilters(SearchFilters filters) async {
    if (filters == state.filters) return;
    emit(state.copyWith(filters: filters));
    if (state.keyword.isNotEmpty) {
      await _dispatchSearch(state.keyword);
    }
  }

  Future<String> _queryForSource(String keyword, String sourceId) async {
    // Keep the selected labels in Chinese on-screen. Pixiv and Danbooru have
    // dedicated local tag dictionaries and their APIs expect native tag keys;
    // Chinese manga sources continue to receive Chinese terms unchanged.
    if (_forceChineseTagQueries) {
      final dictionary = _tagDictionaryStore;
      if (sourceId == 'pixiv' || sourceId == 'danbooru') {
        if (dictionary == null) return keyword.replaceAll(',', ' ');
        try {
          return await dictionary.translateQueryForSource(keyword, sourceId);
        } catch (e) {
          debugPrint('[search] $sourceId 标签词典映射失败，回退中文: $e');
          return keyword.replaceAll(',', ' ');
        }
      }
      return keyword
          .split(RegExp(r'[,，、;；\n]+'))
          .map((tag) => tag.trim())
          .where((tag) => tag.isNotEmpty)
          .join(' ');
    }
    final dictionary = _tagDictionaryStore;
    if (dictionary == null) return keyword;
    try {
      return await dictionary.translateQueryForSource(keyword, sourceId);
    } catch (e) {
      debugPrint('[search] 标签词典映射失败 source=$sourceId: $e');
      return keyword;
    }
  }

  Future<List<MangaSummary>> _applyResultFilters(
      List<MangaSummary> results) async {
    final notBlacklisted = await _applyKeywordBlacklist(results);
    final filters = state.filters;
    final dictionary = _tagDictionaryStore;
    if (dictionary != null) {
      await dictionary.resolveTags([
        ...notBlacklisted.expand((work) => work.tags),
        ...filters.rawTagTokens,
      ]);
    }
    if (filters.isEmpty) return notBlacklisted;
    // The AND condition for detail-page multi-tag searches is enforced by
    // each source's declared native-AND query or independent-query ID
    // intersection. Do not apply a second exact metadata filter: many search
    // summaries omit tags even when the source's tag index matched them.
    return notBlacklisted
        .where((work) => filters.matches(
              work,
              ignoreRequiredTags: _isMultiDetailTagSearch,
            ))
        .toList(growable: false);
  }

  void setAiMode(bool enabled) {
    if (enabled == state.aiMode) return;
    emit(state.copyWith(aiMode: enabled, aiInterpretation: ''));
  }

  /// Starts a global tag search from the detail page.
  ///
  /// The Chinese canonical labels stay visible to the user. Each enabled
  /// source is queried only when its adapter declares tag-search support; some
  /// sources receive a native AND expression, while others use per-tag ID
  /// intersection. Unsupported title-only sources are marked explicitly.
  Future<void> searchByTags(Iterable<String> tags) async {
    final rawTags = tags
        .map((tag) => tag.trim())
        .where((tag) => tag.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (rawTags.isEmpty) return;

    // Resolve all source-native tags before converting them to canonical
    // Chinese labels. Unknown tags keep their original spelling.
    try {
      await _tagDictionaryStore?.resolveTags(rawTags);
    } catch (e) {
      // The built-in/user alias dictionaries can still provide mappings when
      // an optional downloaded SQLite dictionary is unavailable.
      debugPrint('[search] 无法预热标签词典，使用已有映射: $e');
    }
    final selected = rawTags
        .map(TagNormalizer.canonicalOrOriginal)
        .where((tag) => tag.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (selected.isEmpty) return;

    _forceChineseTagQueries = true;
    _activeDetailTagTerms = selected;
    final query = selected.join(', ');

    // A single tapped tag is already enforced by the source-side keyword
    // search. Do not apply an additional client-side tag filter here: many
    // source search summaries (especially manga sources) omit tags entirely,
    // which would hide valid API results and incorrectly show zero results.
    // For multi-tag selection, _fetchSourcePage performs strict AND using
    // either the source's native AND query or independent tag-query ID
    // intersection. Do not require summary tag metadata a second time because
    // some sources omit tags in search cards.
    final tagFilters = selected.length > 1
        ? SearchFilters(requiredTagsText: query)
        : const SearchFilters();

    emit(state.copyWith(
      aggregateMode: true,
      aiMode: false,
      aiInterpretation: '',
      filters: tagFilters,
    ));
    await searchAll(query);
  }

  /// Entry point used by the UI on submit. When AI mode is on, the raw
  /// natural-language [query] is first parsed into a keyword via
  /// [AiService.parseSearchIntent]; the extracted keyword then feeds the normal
  /// single-source or aggregate search. Any failure (AI unusable, parse error,
  /// empty extraction) degrades gracefully to a plain search on [query].
  Future<void> submitQuery(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;

    // Re-submitting the unchanged detail-page tag query keeps the Chinese
    // request mode. A changed/free-text query follows the existing
    // source-specific translation policy.
    if (!_forceChineseTagQueries || trimmed != state.keyword) {
      _forceChineseTagQueries = false;
    }

    if (!state.aiMode || _aiService == null) {
      emit(state.copyWith(aiInterpretation: ''));
      await _dispatchSearch(trimmed);
      return;
    }

    // AI mode: show a transient loading state while parsing intent.
    emit(state.copyWith(
      status: SearchStatus.loading,
      aiInterpretation: '正在理解你的描述…',
    ));

    SearchIntent? intent;
    try {
      intent = await _aiService.parseSearchIntent(trimmed);
    } catch (e) {
      debugPrint('[search] AI 解析搜索意图失败，回退为普通搜索: $e');
      intent = null;
    }

    final effectiveQuery =
        (intent != null && intent.primaryQuery.isNotEmpty)
            ? intent.primaryQuery
            : trimmed;

    final note = (intent != null && intent.primaryQuery.isNotEmpty)
        ? 'AI 理解：“$trimmed” → 关键词「$effectiveQuery」'
            '${intent.tags.isNotEmpty ? '（标签：${intent.tags.join('、')}）' : ''}'
        : 'AI 未能提炼关键词，已按原文搜索。';

    emit(state.copyWith(aiInterpretation: note));
    await _dispatchSearch(effectiveQuery);
  }

  Future<void> _dispatchSearch(String keyword) async {
    if (state.aggregateMode) {
      await searchAll(keyword);
    } else {
      await search(keyword);
    }
  }

  /// Switch between aggregate (cross-source) and single-source modes.
  ///
  /// Re-runs the current keyword (if any) under the newly selected mode so the
  /// UI immediately reflects the switch.
  void setAggregateMode(bool aggregate) {
    if (aggregate == state.aggregateMode) return;
    emit(state.copyWith(
      aggregateMode: aggregate,
      status: SearchStatus.initial,
      results: [],
      slices: const {},
    ));
    if (state.keyword.isNotEmpty) {
      if (aggregate) {
        searchAll(state.keyword);
      } else {
        search(state.keyword);
      }
    }
  }

  // ==========================================================================
  // Single-source path (legacy, backward compatible)
  // ==========================================================================

  Future<void> search(String keyword) async {
    if (keyword.trim().isEmpty) return;
    final source = _registry.get(state.sourceId);
    final firstPage = source?.firstPage ?? 1;
    emit(state.copyWith(
      status: SearchStatus.loading,
      keyword: keyword.trim(),
      results: [],
      currentPage: firstPage,
      hasMore: true,
    ));
    try {
      final rawResults = await _fetchSourcePage(
        state.sourceId,
        keyword.trim(),
        firstPage,
      );
      _seenRawIds
        ..clear()
        ..addAll(rawResults.map((m) => m.id));
      final results = await _applyResultFilters(rawResults);
      emit(state.copyWith(
        status: SearchStatus.loaded,
        results: results,
        hasMore: rawResults.isNotEmpty,
      ));
    } on UnsupportedError catch (e) {
      emit(state.copyWith(
        status: SearchStatus.unsupported,
        hasMore: false,
        errorMessage: e.message.toString(),
      ));
    } catch (e) {
      emit(state.copyWith(status: SearchStatus.error, errorMessage: _formatSearchError(e, sourceId: state.sourceId)));
    }
  }

  Future<void> loadMore() async {
    if (state.status == SearchStatus.loadingMore || !state.hasMore || state.keyword.isEmpty) return;
    emit(state.copyWith(status: SearchStatus.loadingMore));
    try {
      final nextPage = state.currentPage + 1;
      final rawResults = await _fetchSourcePage(
        state.sourceId,
        state.keyword,
        nextPage,
      );
      final unseenRaw = rawResults.where((m) => _seenRawIds.add(m.id)).toList();

      if (rawResults.isNotEmpty && unseenRaw.isEmpty) {
        emit(state.copyWith(status: SearchStatus.loaded, hasMore: false));
        return;
      }

      final newResults = await _applyResultFilters(unseenRaw);
      emit(state.copyWith(
        status: SearchStatus.loaded,
        results: [...state.results, ...newResults],
        currentPage: nextPage,
        // Keep pagination alive when this page contained items but every item
        // was hidden by the blacklist.
        hasMore: rawResults.isNotEmpty,
      ));
    } catch (e) {
      emit(state.copyWith(status: SearchStatus.loaded));
    }
  }

  Future<void> refresh() async {
    if (state.keyword.isEmpty) return;
    if (state.aggregateMode) {
      await searchAll(state.keyword);
      return;
    }
    final source = _registry.get(state.sourceId);
    final firstPage = source?.firstPage ?? 1;
    emit(state.copyWith(
      status: SearchStatus.loading,
      currentPage: firstPage,
      hasMore: true,
    ));
    try {
      final rawResults = await _fetchSourcePage(
        state.sourceId,
        state.keyword,
        firstPage,
      );
      _seenRawIds
        ..clear()
        ..addAll(rawResults.map((m) => m.id));
      final results = await _applyResultFilters(rawResults);
      emit(state.copyWith(
        status: SearchStatus.loaded,
        results: results,
        hasMore: rawResults.isNotEmpty,
      ));
    } on UnsupportedError catch (e) {
      emit(state.copyWith(
        status: SearchStatus.unsupported,
        hasMore: false,
        errorMessage: e.message.toString(),
      ));
    } catch (e) {
      emit(state.copyWith(status: SearchStatus.error, errorMessage: _formatSearchError(e, sourceId: state.sourceId)));
    }
  }

  // ==========================================================================
  // Cross-source (aggregate) path
  // ==========================================================================

  /// Fan out the search over every enabled source concurrently.
  ///
  /// Each source gets its own [SourceSearchSlice]; a single source failing (or
  /// still loading) only marks that slice and never blocks the others. Slices
  /// are seeded synchronously in `registry.enabled` order so the UI can render
  /// per-source loading placeholders immediately.
  Future<void> searchAll(String keyword) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) return;

    final sources = switch (state.filters.workType) {
      WorkTypeFilter.manga => _registry.enabledForWorkType(WorkType.manga),
      WorkTypeFilter.illustration =>
        _registry.enabledForWorkType(WorkType.illustration),
      WorkTypeFilter.all => _registry.enabled,
    };
    if (sources.isEmpty) {
      emit(state.copyWith(
        aggregateMode: true,
        keyword: trimmed,
        status: SearchStatus.error,
        errorMessage: 'No enabled sources',
        slices: const {},
      ));
      return;
    }

    // Seed one loading slice per source, preserving enabled order.
    _seenRawIdsBySource.clear();
    final seeded = <String, SourceSearchSlice>{};
    for (final s in sources) {
      seeded[s.id] = SourceSearchSlice(
        sourceId: s.id,
        status: SearchStatus.loading,
        currentPage: s.firstPage,
      );
    }
    emit(state.copyWith(
      aggregateMode: true,
      keyword: trimmed,
      status: SearchStatus.loading,
      results: [],
      slices: Map.unmodifiable(seeded),
    ));

    await Future.wait(sources.map((s) async {
      try {
        final rawResults = await _fetchSourcePage(s.id, trimmed, s.firstPage);
        _seenRawIdsBySource[s.id] = rawResults.map((m) => m.id).toSet();
        final results = await _applyResultFilters(rawResults);
        _updateSlice(
          s.id,
          (prev) => prev.copyWith(
            status: SearchStatus.loaded,
            results: results,
            hasMore: rawResults.isNotEmpty,
            clearError: true,
          ),
        );
      } on UnsupportedError catch (e) {
        _updateSlice(
          s.id,
          (prev) => prev.copyWith(
            status: SearchStatus.unsupported,
            errorMessage: e.message.toString(),
            hasMore: false,
          ),
        );
      } catch (e) {
        _updateSlice(
          s.id,
          (prev) => prev.copyWith(
            status: SearchStatus.error,
            errorMessage: _formatSearchError(e, sourceId: s.id),
            hasMore: false,
          ),
        );
      }
    }));

    // Overall status: loaded once every slice settled (loaded or error).
    emit(state.copyWith(status: SearchStatus.loaded));

    // Background: persist WorkGroup groupings so the detail page can surface
    // alternative sources for the same work.
    final wgs = _workGroupStore;
    if (wgs != null) {
      final allResults = state.slices.values
          .where((s) => s.status == SearchStatus.loaded)
          .expand((s) => s.results)
          .toList();
      if (allResults.isNotEmpty) {
        // fire-and-forget; failures are non-critical
        wgs.buildAndSave(allResults, merge: true).ignore();
      }
    }
  }

  /// Load the next page for a single source slice in aggregate mode.
  Future<void> loadMoreSource(String sourceId) async {
    final slice = state.slices[sourceId];
    if (slice == null) return;
    if (slice.status == SearchStatus.loadingMore || !slice.hasMore) return;
    if (state.keyword.isEmpty) return;

    _updateSlice(sourceId, (prev) => prev.copyWith(status: SearchStatus.loadingMore));

    try {
      final nextPage = slice.currentPage + 1;
      final rawResults = await _fetchSourcePage(
        sourceId,
        state.keyword,
        nextPage,
      );
      final seen = _seenRawIdsBySource.putIfAbsent(sourceId, () => <String>{});
      final unseenRaw = rawResults.where((m) => seen.add(m.id)).toList();

      if (rawResults.isNotEmpty && unseenRaw.isEmpty) {
        _updateSlice(
          sourceId,
          (prev) => prev.copyWith(status: SearchStatus.loaded, hasMore: false),
        );
        return;
      }

      final newResults = await _applyResultFilters(unseenRaw);
      _updateSlice(
        sourceId,
        (prev) => prev.copyWith(
          status: SearchStatus.loaded,
          results: [...prev.results, ...newResults],
          currentPage: nextPage,
          hasMore: rawResults.isNotEmpty,
        ),
      );
    } catch (e) {
      // Keep prior results; just settle the slice.
      _updateSlice(sourceId, (prev) => prev.copyWith(status: SearchStatus.loaded));
    }
  }

  /// Retry a single failed source slice from its first page.
  Future<void> retrySource(String sourceId) async {
    if (state.keyword.isEmpty) return;
    final source = _registry.get(sourceId);
    final firstPage = source?.firstPage ?? 1;

    _updateSlice(
      sourceId,
      (prev) => prev.copyWith(
        status: SearchStatus.loading,
        currentPage: firstPage,
        hasMore: true,
        clearError: true,
      ),
    );

    try {
      final rawResults = await _fetchSourcePage(
        sourceId,
        state.keyword,
        firstPage,
      );
      _seenRawIdsBySource[sourceId] = rawResults.map((m) => m.id).toSet();
      final results = await _applyResultFilters(rawResults);
      _updateSlice(
        sourceId,
        (prev) => prev.copyWith(
          status: SearchStatus.loaded,
          results: results,
          hasMore: rawResults.isNotEmpty,
          clearError: true,
        ),
      );
    } on UnsupportedError catch (e) {
      _updateSlice(
        sourceId,
        (prev) => prev.copyWith(
          status: SearchStatus.unsupported,
          errorMessage: e.message.toString(),
          hasMore: false,
        ),
      );
    } catch (e) {
      _updateSlice(
        sourceId,
        (prev) => prev.copyWith(
          status: SearchStatus.error,
          errorMessage: _formatSearchError(e, sourceId: sourceId),
          hasMore: false,
        ),
      );
    }
  }

  /// Flattened cross-source results with near-duplicate titles collapsed.
  ///
  /// Slices already contain no intra-source duplicates; this only collapses the
  /// *same work surfaced by multiple sources* using a normalized title key, so
  /// the aggregated list shows each work once (first source in enabled order
  /// wins). Per-source grouped display should read [SearchState.slices] instead.
  List<MangaSummary> get dedupedAggregatedResults {
    final seen = <String>{};
    final out = <MangaSummary>[];
    for (final slice in state.slices.values) {
      for (final m in slice.results) {
        final key = _dedupKey(m);
        if (seen.add(key)) {
          out.add(m);
        }
      }
    }
    return out;
  }

  String _dedupKey(MangaSummary m) {
    final title = _normalizeTitle(m.title);
    final author = _normalizeTitle(m.author);
    // Manga and illustration titles are separate namespaces; a comic and an
    // artwork sharing a caption must never collapse into one result.
    if (title.isEmpty) return '${m.workType.name}:${m.sourceId}:${m.id}';
    final identity = author.isEmpty ? title : '$title\u0000$author';
    return '${m.workType.name}:$identity';
  }

  /// Normalize a title/author for cross-source matching: trim, collapse
  /// whitespace, lowercase, and fold full-width ASCII into half-width so
  /// "ＯＮＥ ＰＩＥＣＥ" and "one piece" match.
  static String _normalizeTitle(String input) {
    final buffer = StringBuffer();
    for (final rune in input.runes) {
      // Full-width ASCII (！-～, U+FF01–U+FF5E) → half-width (U+0021–U+007E).
      if (rune >= 0xFF01 && rune <= 0xFF5E) {
        buffer.writeCharCode(rune - 0xFEE0);
      } else if (rune == 0x3000) {
        // Full-width space → normal space.
        buffer.writeCharCode(0x20);
      } else {
        buffer.writeCharCode(rune);
      }
    }
    return buffer
        .toString()
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Apply [update] to the slice for [sourceId] and emit the new state.
  ///
  /// No-op if the slice no longer exists (e.g. mode switched mid-flight).
  void _updateSlice(
    String sourceId,
    SourceSearchSlice Function(SourceSearchSlice prev) update,
  ) {
    final prev = state.slices[sourceId];
    if (prev == null) return;
    final next = Map<String, SourceSearchSlice>.from(state.slices);
    next[sourceId] = update(prev);
    emit(state.copyWith(slices: Map.unmodifiable(next)));
  }
}
