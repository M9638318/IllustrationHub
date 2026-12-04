import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:comic_reader/data/local/settings_store.dart';
import 'package:comic_reader/core/utils/keyword_blacklist.dart';
import 'package:comic_reader/domain/repositories/manga_repository.dart';
import 'package:comic_reader/data/sources/source_registry.dart';
import 'discovery_state.dart';

class DiscoveryCubit extends Cubit<DiscoveryState> {
  final MangaRepository _repository;
  final SourceRegistry _registry;
  final SettingsStore _settingsStore;
  List<String> _keywordBlacklist = const [];
  final Set<String> _seenRawIds = {};

  DiscoveryCubit({
    required MangaRepository repository,
    required SourceRegistry registry,
    required SettingsStore settingsStore,
  })  : _repository = repository,
        _registry = registry,
        _settingsStore = settingsStore,
        super(const DiscoveryState());

  Future<void> init() async {
    final settings = await _settingsStore.load();
    _keywordBlacklist = KeywordBlacklist.normalize(settings.keywordBlacklist);
    final source = _registry.defaultSource;
    if (source == null) return;
    emit(state.copyWith(
      sourceId: source.id,
      filterOptions: source.discoveryFilters,
      filters: {for (final f in source.discoveryFilters) f.name: f.defaultValue},
      viewMode: settings.discoveryViewMode,
    ));
    loadDiscovery();
  }

  void toggleViewMode() {
    final newMode = state.viewMode == DiscoveryViewMode.grid
        ? DiscoveryViewMode.list
        : DiscoveryViewMode.grid;
    emit(state.copyWith(viewMode: newMode));
    _persistViewMode(newMode);
  }

  Future<void> _persistViewMode(DiscoveryViewMode mode) async {
    final settings = await _settingsStore.load();
    await _settingsStore.save(settings.copyWith(discoveryViewMode: mode));
  }

  void changeSource(String sourceId) {
    final source = _registry.get(sourceId);
    if (source == null) return;
    emit(state.copyWith(
      sourceId: sourceId,
      filterOptions: source.discoveryFilters,
      filters: {for (final f in source.discoveryFilters) f.name: f.defaultValue},
      manga: [],
      currentPage: 1,
      hasMore: true,
    ));
    loadDiscovery();
  }

  void changeFilter(String name, String value) {
    final newFilters = Map<String, String>.from(state.filters);
    newFilters[name] = value;
    emit(state.copyWith(
      filters: newFilters,
      manga: [],
      currentPage: 1,
      hasMore: true,
    ));
    loadDiscovery();
  }

  Future<void> loadDiscovery() async {
    if (state.sourceId.isEmpty) return;
    _keywordBlacklist = KeywordBlacklist.normalize(
      (await _settingsStore.load()).keywordBlacklist,
    );
    _seenRawIds.clear();
    emit(state.copyWith(status: DiscoveryStatus.loading));
    try {
      final source = _registry.get(state.sourceId);
      final firstPage = source?.firstPage ?? 1;
      final rawResults = await _repository.getDiscovery(state.sourceId, firstPage, state.filters);
      _seenRawIds.addAll(rawResults.map((m) => m.id));
      final results = KeywordBlacklist.filter(rawResults, _keywordBlacklist);
      emit(state.copyWith(
        status: DiscoveryStatus.loaded,
        manga: results,
        currentPage: firstPage,
        hasMore: rawResults.isNotEmpty,
        errorMessage: null,
      ));
    } catch (e) {
      emit(state.copyWith(status: DiscoveryStatus.error, errorMessage: e.toString()));
    }
  }

  Future<void> loadMore() async {
    if (state.status == DiscoveryStatus.loadingMore || !state.hasMore) return;
    _keywordBlacklist = KeywordBlacklist.normalize(
      (await _settingsStore.load()).keywordBlacklist,
    );
    emit(state.copyWith(status: DiscoveryStatus.loadingMore));
    try {
      final nextPage = state.currentPage + 1;
      final rawResults = await _repository.getDiscovery(state.sourceId, nextPage, state.filters);

      // Track raw IDs, including hidden entries, so a source that repeats the
      // same page cannot keep pagination alive forever.
      final unseenRaw = rawResults.where((m) => _seenRawIds.add(m.id)).toList();
      if (rawResults.isNotEmpty && unseenRaw.isEmpty) {
        emit(state.copyWith(status: DiscoveryStatus.loaded, hasMore: false));
        return;
      }

      final newResults = KeywordBlacklist.filter(unseenRaw, _keywordBlacklist);
      emit(state.copyWith(
        status: DiscoveryStatus.loaded,
        manga: [...state.manga, ...newResults],
        currentPage: nextPage,
        // A page containing only blocked items still means the source may
        // have more pages. The empty-state UI exposes a manual next-page action.
        hasMore: rawResults.isNotEmpty,
      ));
    } catch (e) {
      emit(state.copyWith(status: DiscoveryStatus.loaded));
    }
  }

  Future<void> refresh() async {
    emit(state.copyWith(manga: [], currentPage: 1, hasMore: true));
    await loadDiscovery();
  }
}
