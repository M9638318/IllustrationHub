import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:get_it/get_it.dart';
import 'package:comic_reader/domain/entities/entities.dart';
import 'package:comic_reader/presentation/search/widgets/tag_autocomplete_input.dart';
import 'package:comic_reader/domain/repositories/manga_repository.dart';
import 'package:comic_reader/data/sources/source_registry.dart';
import 'package:comic_reader/core/ai/ai_service.dart';
import 'package:comic_reader/data/local/work_group_store.dart';
import 'package:comic_reader/data/local/settings_store.dart';
import 'package:comic_reader/data/local/tag_dictionary_store.dart';
import 'package:comic_reader/presentation/common/manga_cover_image.dart';
import 'package:comic_reader/presentation/common/cloudflare_dialog.dart';
import 'package:comic_reader/presentation/artwork/danbooru_account_screen.dart';
import 'package:comic_reader/app/router/routes.dart';
import 'bloc/search_cubit.dart';
import 'bloc/search_state.dart';
import 'bloc/search_filters.dart';

class SearchScreen extends StatelessWidget {
  final List<String> initialTags;

  const SearchScreen({super.key, this.initialTags = const []});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) {
        final cubit = SearchCubit(
          repository: GetIt.instance<MangaRepository>(),
          registry: GetIt.instance<SourceRegistry>(),
          aiService: GetIt.instance<AiService>(),
          workGroupStore: GetIt.instance<WorkGroupStore>(),
          settingsStore: GetIt.instance<SettingsStore>(),
          tagDictionaryStore: GetIt.instance<TagDictionaryStore>(),
        )..init();
        if (initialTags.isNotEmpty) {
          unawaited(cubit.searchByTags(initialTags));
        }
        return cubit;
      },
      child: _SearchView(initialTags: initialTags),
    );
  }
}

class _SearchView extends StatefulWidget {
  final List<String> initialTags;

  const _SearchView({required this.initialTags});

  @override
  State<_SearchView> createState() => _SearchViewState();
}

class _SearchViewState extends State<_SearchView> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialTags.join(', '));
  }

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

  Future<void> _showAdvancedFilters(
      BuildContext context, SearchCubit cubit) async {
    final filters = await showModalBottomSheet<SearchFilters>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _AdvancedSearchSheet(initial: cubit.state.filters),
    );
    if (filters != null) await cubit.setFilters(filters);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: '搜索漫画或插画...',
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
                prev.sortMode != curr.sortMode ||
                prev.filters != curr.filters,
            builder: (context, state) {
              final cubit = context.read<SearchCubit>();
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (state.filters.requiredTags.isNotEmpty) ...[
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              state.filters.requiredTags.length > 1
                                  ? '多标签 AND 搜索：作品必须同时包含以下全部标签'
                                  : '标签搜索：作品必须包含此标签',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 5),
                            Wrap(
                              spacing: 5,
                              runSpacing: 4,
                              children: state.filters.requiredTags.map((tag) => Chip(
                                label: Text(tag, style: const TextStyle(fontSize: 10)),
                                visualDensity: VisualDensity.compact,
                                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                padding: EdgeInsets.zero,
                              )).toList(growable: false),
                            ),
                          ],
                        ),
                      ),
                    ],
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
                              SearchSortMode.newest => loaded.any((item) =>
                                  item.publishedAt != null || item.updateTime != null),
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
                        const SizedBox(width: 2),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            minimumSize: const Size(0, 32),
                          ),
                          onPressed: () => _showAdvancedFilters(context, cubit),
                          icon: const Icon(Icons.tune, size: 17),
                          label: Text(
                            state.filters.activeCount == 0
                                ? '筛选'
                                : '筛选 ${state.filters.activeCount}',
                            style: const TextStyle(fontSize: 12),
                          ),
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

class _AdvancedSearchSheet extends StatefulWidget {
  final SearchFilters initial;

  const _AdvancedSearchSheet({required this.initial});

  @override
  State<_AdvancedSearchSheet> createState() => _AdvancedSearchSheetState();
}

class _AdvancedSearchSheetState extends State<_AdvancedSearchSheet> {
  late final TextEditingController _requiredTags =
      TextEditingController(text: widget.initial.requiredTagsText);
  late final TextEditingController _excludedTags =
      TextEditingController(text: widget.initial.excludedTagsText);
  late final TextEditingController _author =
      TextEditingController(text: widget.initial.authorQuery);
  late WorkTypeFilter _workType = widget.initial.workType;
  String _tagCategory = 'all';
  late DateTime? _from = widget.initial.publishedFrom;
  late DateTime? _to = widget.initial.publishedTo;

  @override
  void dispose() {
    _requiredTags.dispose();
    _excludedTags.dispose();
    _author.dispose();
    super.dispose();
  }

  String _dateLabel(DateTime? date) => date == null
      ? '不限'
      : '${date.year.toString().padLeft(4, '0')}-'
          '${date.month.toString().padLeft(2, '0')}-'
          '${date.day.toString().padLeft(2, '0')}';

  Future<DateTime?> _pickDate(DateTime? current, {DateTime? firstDate}) {
    final now = DateTime.now();
    return showDatePicker(
      context: context,
      initialDate: current ?? firstDate ?? now,
      firstDate: DateTime(1990),
      lastDate: DateTime(now.year + 5),
    );
  }

  void _apply() {
    if (_from != null && _to != null && _from!.isAfter(_to!)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('开始日期不能晚于结束日期')),
      );
      return;
    }
    Navigator.of(context).pop(SearchFilters(
      requiredTagsText: _requiredTags.text.trim(),
      excludedTagsText: _excludedTags.text.trim(),
      authorQuery: _author.text.trim(),
      workType: _workType,
      publishedFrom: _from,
      publishedTo: _to,
    ));
  }

  void _clear() {
    setState(() {
      _requiredTags.clear();
      _excludedTags.clear();
      _author.clear();
      _workType = WorkTypeFilter.all;
      _tagCategory = 'all';
      _from = null;
      _to = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.82,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('高级搜索筛选',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                  ),
                  TextButton(onPressed: _clear, child: const Text('清除')),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                children: [
                  const Text('内容类型', style: TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  SegmentedButton<WorkTypeFilter>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: WorkTypeFilter.all, label: Text('全部')),
                      ButtonSegment(value: WorkTypeFilter.manga, label: Text('漫画')),
                      ButtonSegment(value: WorkTypeFilter.illustration, label: Text('插画')),
                    ],
                    selected: {_workType},
                    onSelectionChanged: (selected) =>
                        setState(() => _workType = selected.first),
                  ),
                  const SizedBox(height: 18),
                  DropdownButtonFormField<String>(
                    value: _tagCategory,
                    decoration: const InputDecoration(
                      labelText: '标签类别（联想筛选）',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: const [
                      DropdownMenuItem(value: 'all', child: Text('全部类别')),
                      DropdownMenuItem(value: 'general', child: Text('一般标签')),
                      DropdownMenuItem(value: 'artist', child: Text('画师')),
                      DropdownMenuItem(value: 'copyright', child: Text('作品 / IP')),
                      DropdownMenuItem(value: 'character', child: Text('角色')),
                      DropdownMenuItem(value: 'meta', child: Text('元数据')),
                      DropdownMenuItem(value: 'design', child: Text('设计')),
                      DropdownMenuItem(value: 'other', child: Text('其他')),
                    ],
                    onChanged: (value) => setState(() => _tagCategory = value ?? 'all'),
                  ),
                  const SizedBox(height: 12),
                  TagAutocompleteInput(
                    controller: _requiredTags,
                    label: '必须包含的标签',
                    hint: '例如：白发, 制服, 猫耳',
                    category: _tagCategory,
                  ),
                  const SizedBox(height: 12),
                  TagAutocompleteInput(
                    controller: _excludedTags,
                    label: '排除标签',
                    hint: '例如：机甲, 恐怖',
                    category: _tagCategory,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _author,
                    decoration: const InputDecoration(
                      labelText: '作者筛选',
                      hintText: '输入作者名称关键词',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text('发布时间 / 更新时间',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final date = await _pickDate(_from);
                            if (date != null) setState(() => _from = date);
                          },
                          icon: const Icon(Icons.calendar_today, size: 16),
                          label: Text('从 ${_dateLabel(_from)}'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final date = await _pickDate(_to, firstDate: _from);
                            if (date != null) setState(() => _to = date);
                          },
                          icon: const Icon(Icons.event, size: 16),
                          label: Text('到 ${_dateLabel(_to)}'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    '筛选在本地对已返回的作品信息执行。来源没有提供标签或日期时，该作品无法通过相应条件；未提供这些信息的来源不会被假装成已支持服务器筛选。',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _apply,
                    icon: const Icon(Icons.search),
                    label: const Text('应用筛选并重新搜索'),
                  ),
                ),
              ),
            ),
          ],
        ),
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
        if (state.status == SearchStatus.unsupported) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                state.errorMessage ?? '此来源暂不支持标签搜索',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.grey),
              ),
            ),
          );
        }
        if (state.status == SearchStatus.error) {
          final isCloudflare = state.errorMessage?.contains('Cloudflare') == true;
          final source = context.read<SearchCubit>().registry.get(state.sourceId);
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isCloudflare ? Icons.shield_outlined : Icons.error_outline,
                    size: 42,
                    color: isCloudflare ? Colors.orange : Theme.of(context).colorScheme.error,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    state.errorMessage ?? '搜索失败',
                    textAlign: TextAlign.center,
                  ),
                  if (isCloudflare) ...[
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: () async {
                        final opened = await showCloudflareDialog(
                          context,
                          sourceId: state.sourceId,
                          sourceName: source?.name,
                        );
                        if (opened && context.mounted) {
                          await context.read<SearchCubit>().refresh();
                        }
                      },
                      icon: const Icon(Icons.verified_user_outlined),
                      label: const Text('去验证并重试'),
                    ),
                    if (state.sourceId == 'danbooru') ...[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () async {
                          await Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) => const DanbooruAccountScreen(),
                            ),
                          );
                          if (context.mounted) {
                            await context.read<SearchCubit>().refresh();
                          }
                        },
                        icon: const Icon(Icons.settings_outlined),
                        label: const Text('配置 Danbooru 用户 ID / 验证设置'),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          );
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
                )
              else if (slice.status == SearchStatus.unsupported)
                const Text(
                  '不支持标签搜索',
                  style: TextStyle(fontSize: 11, color: Colors.grey),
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
        if (slice.status == SearchStatus.unsupported)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              slice.errorMessage ?? '此来源暂不支持标签 AND 搜索',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          )
        else if (slice.status == SearchStatus.error)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  slice.errorMessage ?? '加载失败',
                  style: const TextStyle(fontSize: 12, color: Colors.red),
                ),
                if (slice.errorMessage?.contains('Cloudflare') == true)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () async {
                        final opened = await showCloudflareDialog(
                          context,
                          sourceId: slice.sourceId,
                          sourceName: sourceName,
                        );
                        if (opened && context.mounted) {
                          await cubit.retrySource(slice.sourceId);
                        }
                      },
                      icon: const Icon(Icons.verified_user_outlined, size: 16),
                      label: const Text('去验证并重试'),
                    ),
                  ),
              ],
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
