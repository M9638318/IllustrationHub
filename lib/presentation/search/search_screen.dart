import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:get_it/get_it.dart';
import 'package:comic_reader/domain/entities/entities.dart';
import 'package:comic_reader/domain/repositories/manga_repository.dart';
import 'package:comic_reader/data/sources/source_registry.dart';
import 'package:comic_reader/core/ai/ai_service.dart';
import 'package:comic_reader/data/local/work_group_store.dart';
import 'package:comic_reader/data/local/settings_store.dart';
import 'package:comic_reader/presentation/common/manga_cover_image.dart';
import 'package:comic_reader/app/router/routes.dart';
import 'bloc/search_cubit.dart';
import 'bloc/search_state.dart';

class SearchScreen extends StatelessWidget {
  const SearchScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => SearchCubit(
        repository: GetIt.instance<MangaRepository>(),
        registry: GetIt.instance<SourceRegistry>(),
        aiService: GetIt.instance<AiService>(),
        workGroupStore: GetIt.instance<WorkGroupStore>(),
        settingsStore: GetIt.instance<SettingsStore>(),
      )..init(),
      child: const _SearchView(),
    );
  }
}

class _SearchView extends StatefulWidget {
  const _SearchView();

  @override
  State<_SearchView> createState() => _SearchViewState();
}

class _SearchViewState extends State<_SearchView> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit(BuildContext context, String value) {
    final cubit = context.read<SearchCubit>();
    cubit.submitQuery(value);
  }

  void _showSourcePicker(BuildContext context, SearchCubit cubit) {
    final sources = cubit.registry.enabled;
    showModalBottomSheet(
      context: context,
      builder: (ctx) => ListView.builder(
        shrinkWrap: true,
        itemCount: sources.length,
        itemBuilder: (ctx, i) => ListTile(
          title: Text(sources[i].name),
          subtitle: Text(sources[i].description ?? ''),
          onTap: () {
            Navigator.pop(ctx);
            cubit.changeSource(sources[i].id);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: '搜索漫画...',
            border: InputBorder.none,
          ),
          textInputAction: TextInputAction.search,
          onSubmitted: (value) => _submit(context, value),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.search),
            onPressed: () => _submit(context, _controller.text),
          ),
        ],
      ),
      body: Column(
        children: [
          // Aggregate / single-source toggle
          BlocBuilder<SearchCubit, SearchState>(
            buildWhen: (prev, curr) =>
                prev.aggregateMode != curr.aggregateMode ||
                prev.sourceId != curr.sourceId ||
                prev.aiMode != curr.aiMode ||
                prev.aiInterpretation != curr.aiInterpretation ||
                prev.sortMode != curr.sortMode,
            builder: (context, state) {
              final cubit = context.read<SearchCubit>();
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _ModeToggle(
                          aggregateMode: state.aggregateMode,
                          onChanged: (aggregate) =>
                              cubit.setAggregateMode(aggregate),
                        ),
                        const Spacer(),
                        _AiToggle(
                          aiMode: state.aiMode,
                          onChanged: (v) => cubit.setAiMode(v),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    // Source picker and ordering controls share one compact row.
                    Row(
                      children: [
                        Expanded(
                          child: !state.aggregateMode
                              ? GestureDetector(
                                  onTap: () => _showSourcePicker(context, cubit),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.source_outlined,
                                          size: 16, color: Colors.grey),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Text(
                                          cubit.registry.get(state.sourceId)?.name ??
                                              '选择源',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              fontSize: 13, color: Colors.blue),
                                        ),
                                      ),
                                      const Icon(Icons.arrow_drop_down,
                                          size: 18, color: Colors.blue),
                                    ],
                                  ),
                                )
                              : const Text(
                                  '聚合所有已启用源',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 13, color: Colors.grey),
                                ),
                        ),
                        _SearchSortPicker(
                          value: state.sortMode,
                          onChanged: (mode) {
                            cubit.setSortMode(mode);
                            final loaded = state.aggregateMode
                                ? state.slices.values.expand((slice) => slice.results)
                                : state.results;
                            final supported = switch (mode) {
                              SearchSortMode.views =>
                                loaded.any((item) => item.viewCount != null),
                              SearchSortMode.likes =>
                                loaded.any((item) => item.likeCount != null),
                              SearchSortMode.downloads =>
                                loaded.any((item) => item.downloadCount != null),
                              SearchSortMode.newest =>
                                loaded.any((item) => item.updateTime != null),
                              SearchSortMode.relevance => true,
                            };
                            if (!supported && mode != SearchSortMode.relevance) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('当前来源没有提供该排序指标，暂时无法按此指标区分结果。'),
                                  duration: Duration(seconds: 2),
                                ),
                              );
                            }
                          },
                        ),
                      ],
                    ),
                    if (state.aiMode && state.aiInterpretation.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.auto_awesome,
                              size: 14, color: Colors.deepPurple),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              state.aiInterpretation,
                              style: const TextStyle(
                                  fontSize: 12, color: Colors.deepPurple),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
          const Divider(height: 1),
          Expanded(
            child: BlocBuilder<SearchCubit, SearchState>(
              builder: (context, state) {
                if (state.aggregateMode) {
                  return const _AggregateResults();
                }
                return const _SingleSourceResults();
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchSortPicker extends StatelessWidget {
  final SearchSortMode value;
  final ValueChanged<SearchSortMode> onChanged;

  const _SearchSortPicker({required this.value, required this.onChanged});

  static const _labels = <SearchSortMode, String>{
    SearchSortMode.relevance: '默认排序',
    SearchSortMode.views: '点击量',
    SearchSortMode.likes: '点赞量',
    SearchSortMode.downloads: '下载量',
    SearchSortMode.newest: '发布时间',
  };

  @override
  Widget build(BuildContext context) {
    return DropdownButtonHideUnderline(
      child: DropdownButton<SearchSortMode>(
        value: value,
        isDense: true,
        icon: const Icon(Icons.sort, size: 18),
        style: Theme.of(context).textTheme.bodySmall,
        items: _labels.entries
            .map((entry) => DropdownMenuItem<SearchSortMode>(
                  value: entry.key,
                  child: Text(entry.value, style: const TextStyle(fontSize: 12)),
                ))
            .toList(),
        onChanged: (mode) {
          if (mode != null) onChanged(mode);
        },
      ),
    );
  }
}

class _ModeToggle extends StatelessWidget {
  final bool aggregateMode;
  final ValueChanged<bool> onChanged;
  const _ModeToggle({required this.aggregateMode, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<bool>(
      showSelectedIcon: false,
      style: const ButtonStyle(
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      segments: const [
        ButtonSegment(value: false, label: Text('单源', style: TextStyle(fontSize: 12))),
        ButtonSegment(value: true, label: Text('聚合', style: TextStyle(fontSize: 12))),
      ],
      selected: {aggregateMode},
      onSelectionChanged: (set) => onChanged(set.first),
    );
  }
}

/// Small toggle enabling AI natural-language search interpretation.
class _AiToggle extends StatelessWidget {
  final bool aiMode;
  final ValueChanged<bool> onChanged;
  const _AiToggle({required this.aiMode, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => onChanged(!aiMode),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.auto_awesome,
              size: 16,
              color: aiMode ? Colors.deepPurple : Colors.grey,
            ),
            const SizedBox(width: 4),
            Text(
              'AI 搜索',
              style: TextStyle(
                fontSize: 12,
                color: aiMode ? Colors.deepPurple : Colors.grey,
                fontWeight: aiMode ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Single-source result list (original behavior).
class _SingleSourceResults extends StatefulWidget {
  const _SingleSourceResults();

  @override
  State<_SingleSourceResults> createState() => _SingleSourceResultsState();
}

class _SingleSourceResultsState extends State<_SingleSourceResults> {
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// When the first page returns fewer results than fill a screen, the list is
  /// not scrollable, so no ScrollEndNotification will ever fire and the
  /// "loading more" spinner would spin forever. Probe for the next page once
  /// after layout so the cubit can settle `hasMore` to false.
  void _autoLoadIfNotScrollable(SearchState state) {
    if (!state.hasMore || state.status != SearchStatus.loaded) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      if (_scrollController.position.maxScrollExtent > 0) return;
      context.read<SearchCubit>().loadMore();
    });
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<SearchCubit, SearchState>(
      builder: (context, state) {
        if (state.status == SearchStatus.initial) {
          return const Center(
            child: Text('输入关键词搜索', style: TextStyle(color: Colors.grey)),
          );
        }
        if (state.status == SearchStatus.loading) {
          return const Center(child: CircularProgressIndicator());
        }
        if (state.status == SearchStatus.error) {
          return Center(child: Text(state.errorMessage ?? '搜索失败'));
        }
        if (state.results.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('没有可显示的结果', style: TextStyle(color: Colors.grey)),
                if (state.hasMore) ...[
                  const SizedBox(height: 8),
                  const Text(
                    '当前页面可能有内容被关键词黑名单过滤',
                    style: TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.tonal(
                    onPressed: () => context.read<SearchCubit>().loadMore(),
                    child: const Text('加载下一页'),
                  ),
                ],
              ],
            ),
          );
        }
        _autoLoadIfNotScrollable(state);
        final displayResults = state.sortedResults;
        return NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (notification is ScrollEndNotification &&
                notification.metrics.extentAfter < 200) {
              context.read<SearchCubit>().loadMore();
            }
            return false;
          },
          child: RefreshIndicator(
            onRefresh: () => context.read<SearchCubit>().refresh(),
            child: ListView.builder(
              controller: _scrollController,
              itemCount: displayResults.length + (state.hasMore ? 1 : 0),
              itemBuilder: (context, index) {
                if (index >= displayResults.length) {
                  return const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                  );
                }
                return _SearchResultItem(manga: displayResults[index]);
              },
            ),
          ),
        );
      },
    );
  }
}

/// Aggregate results grouped per source.
class _AggregateResults extends StatelessWidget {
  const _AggregateResults();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<SearchCubit, SearchState>(
      builder: (context, state) {
        if (state.status == SearchStatus.initial) {
          return const Center(
            child: Text('输入关键词聚合搜索', style: TextStyle(color: Colors.grey)),
          );
        }
        if (state.status == SearchStatus.error && state.slices.isEmpty) {
          return Center(child: Text(state.errorMessage ?? '搜索失败'));
        }
        final slices = state.slices.values.toList();
        if (slices.isEmpty) {
          return const Center(child: CircularProgressIndicator());
        }
        final cubit = context.read<SearchCubit>();
        return RefreshIndicator(
          onRefresh: () => cubit.refresh(),
          child: ListView.builder(
            itemCount: slices.length,
            itemBuilder: (context, index) {
              return _SourceGroup(slice: slices[index], sortMode: state.sortMode);
            },
          ),
        );
      },
    );
  }
}

/// A collapsible group showing one source's results/loading/error state.
class _SourceGroup extends StatelessWidget {
  final SourceSearchSlice slice;
  final SearchSortMode sortMode;
  const _SourceGroup({required this.slice, required this.sortMode});

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<SearchCubit>();
    final source = cubit.registry.get(slice.sourceId);
    final sourceName = source?.name ?? slice.sourceId;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Source header
        Container(
          width: double.infinity,
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              const Icon(Icons.source_outlined, size: 16, color: Colors.grey),
              const SizedBox(width: 6),
              Text(
                sourceName,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
              ),
              const SizedBox(width: 8),
              if (slice.status == SearchStatus.loading ||
                  slice.status == SearchStatus.loadingMore)
                const SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else if (slice.status == SearchStatus.loaded)
                Text(
                  '${slice.results.length} 条',
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              const Spacer(),
              if (slice.status == SearchStatus.error)
                TextButton.icon(
                  onPressed: () => cubit.retrySource(slice.sourceId),
                  icon: const Icon(Icons.refresh, size: 14),
                  label: const Text('重试', style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
            ],
          ),
        ),
        // Source body
        if (slice.status == SearchStatus.error)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              slice.errorMessage ?? '加载失败',
              style: const TextStyle(fontSize: 12, color: Colors.red),
            ),
          )
        else if (slice.status == SearchStatus.loaded && slice.results.isEmpty)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text('没有结果', style: TextStyle(fontSize: 12, color: Colors.grey)),
          )
        else
          ...slice.getSortedResults(sortMode).map((m) => _SearchResultItem(manga: m)),
        // Load more for this source
        if (slice.status == SearchStatus.loaded && slice.hasMore)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Center(
              child: TextButton(
                onPressed: () => cubit.loadMoreSource(slice.sourceId),
                child: const Text('加载更多', style: TextStyle(fontSize: 12)),
              ),
            ),
          )
        else if (slice.status == SearchStatus.loadingMore)
          const Padding(
            padding: EdgeInsets.all(8),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          ),
      ],
    );
  }
}

class _SearchResultItem extends StatelessWidget {
  final MangaSummary manga;
  const _SearchResultItem({required this.manga});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: SizedBox(
          width: 48,
          height: 64,
          child: MangaCoverImage(
            imageUrl: manga.coverUrl,
            headers: manga.headers,
            sourceId: manga.sourceId,
            fit: BoxFit.cover,
          ),
        ),
      ),
      title: Text(manga.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(manga.author, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: manga.latestChapter != null
          ? Text(manga.latestChapter!, style: const TextStyle(fontSize: 11, color: Colors.grey))
          : null,
      onTap: () => context.push(AppRoutes.detailPath(manga.sourceId, manga.id)),
    );
  }
}
