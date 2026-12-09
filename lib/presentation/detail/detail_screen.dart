import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:comic_reader/domain/entities/entities.dart';
import 'package:comic_reader/domain/repositories/manga_repository.dart';
import 'package:comic_reader/data/local/favorites_store.dart';
import 'package:comic_reader/data/local/reading_history_store.dart';
import 'package:comic_reader/data/local/chapter_cache_service.dart';
import 'package:comic_reader/data/local/download_manager.dart';
import 'package:comic_reader/data/local/ai_metadata_store.dart';
import 'package:comic_reader/data/local/work_group_store.dart';
import 'package:comic_reader/data/local/tag_dictionary_store.dart';
import 'package:comic_reader/core/utils/tag_normalizer.dart';
import 'package:comic_reader/core/ai/ai_service.dart';
import 'package:comic_reader/data/sources/source_registry.dart';
import 'package:comic_reader/presentation/common/manga_cover_image.dart';
import 'package:comic_reader/app/router/routes.dart';
import 'package:comic_reader/presentation/common/cloudflare_dialog.dart';
import 'bloc/detail_cubit.dart';
import 'bloc/detail_state.dart';
import 'bloc/download_cubit.dart';
import 'bloc/download_state.dart';

class DetailScreen extends StatelessWidget {
  final String sourceId;
  final String mangaId;

  const DetailScreen({super.key, required this.sourceId, required this.mangaId});

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider(
          create: (_) => DetailCubit(
            repository: GetIt.instance<MangaRepository>(),
            favoritesStore: GetIt.instance<FavoritesStore>(),
            historyStore: GetIt.instance<ReadingHistoryStore>(),
            tagDictionaryStore: GetIt.instance<TagDictionaryStore>(),
            sourceId: sourceId,
            mangaId: mangaId,
          )..loadDetail(),
        ),
        BlocProvider(
          create: (context) => DownloadCubit(
            cacheService: GetIt.instance<ChapterCacheService>(),
            repository: GetIt.instance<MangaRepository>(),
            downloadManager: GetIt.instance<DownloadManager>(),
            sourceId: sourceId,
            mangaId: mangaId,
            // Lazily reads DetailCubit's loaded manga title at download-tap
            // time (this cubit is built before DetailCubit finishes loading,
            // so the title isn't available synchronously here). DetailCubit
            // is provided earlier in this same MultiBlocProvider list, so it
            // is already reachable from this create() callback's context.
            mangaTitleProvider: () =>
                context.read<DetailCubit>().state.manga?.title,
          ),
        ),
      ],
      child: const _DetailView(),
    );
  }
}

class _DetailView extends StatelessWidget {
  const _DetailView();

  @override
  Widget build(BuildContext context) {
    return BlocListener<DetailCubit, DetailState>(
      listenWhen: (prev, curr) => prev.chapters.isEmpty && curr.chapters.isNotEmpty,
      listener: (context, state) {
        // Check which chapters are already cached
        context.read<DownloadCubit>().checkCachedChapters(state.chapters);
      },
      child: BlocBuilder<DetailCubit, DetailState>(
        builder: (context, state) {
          if (state.status == DetailStatus.loading) {
            return const Scaffold(body: Center(child: CircularProgressIndicator()));
          }
          if (state.status == DetailStatus.error) {
            final isCfError = state.errorMessage?.contains('CloudflareException') == true ||
                state.errorMessage?.contains('Cloudflare') == true;
            return Scaffold(
              appBar: AppBar(),
              body: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isCfError ? Icons.shield_outlined : Icons.error_outline,
                      size: 48,
                      color: isCfError ? Colors.orange : Colors.red,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      isCfError ? '需要完成 Cloudflare 验证' : (state.errorMessage ?? '加载失败'),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    if (isCfError)
                      FilledButton.icon(
                        onPressed: () async {
                          await showCloudflareDialog(context, sourceId: context.read<DetailCubit>().sourceId);
                        },
                        icon: const Icon(Icons.verified_user_outlined, size: 18),
                        label: const Text('去验证'),
                      ),
                    if (isCfError) const SizedBox(height: 8),
                    ElevatedButton(
                      onPressed: () => context.read<DetailCubit>().loadDetail(),
                      child: const Text('重试'),
                    ),
                    _AlternativeSourcesList(
                      sourceId: context.read<DetailCubit>().sourceId,
                      mangaId: context.read<DetailCubit>().mangaId,
                      inErrorState: true,
                    ),
                  ],
                ),
              ),
            );
          }
          final manga = state.manga;
          if (manga == null) return const Scaffold(body: SizedBox.shrink());
          return Scaffold(
            body: RefreshIndicator(
              onRefresh: () => context.read<DetailCubit>().refresh(),
              child: CustomScrollView(
                slivers: [
                  _buildHeader(context, manga, state.isFavorite),
                  _buildInfo(context, manga),
                  _buildChapterHeader(context, state),
                  _buildChapterGrid(context, state),
                  _buildChaptersErrorBanner(context, state),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildHeader(BuildContext context, MangaDetail manga, bool isFavorite) {
    return SliverAppBar(
      expandedHeight: 260,
      pinned: true,
      actions: [
        IconButton(
          icon: const Icon(Icons.share_outlined),
          tooltip: '分享作品',
          onPressed: () => _showWorkShareSheet(context, manga),
        ),
        IconButton(
          icon: Icon(
            isFavorite ? Icons.favorite : Icons.favorite_border,
            color: isFavorite ? Colors.red : null,
          ),
          onPressed: () => context.read<DetailCubit>().toggleFavorite(),
        ),
      ],
      flexibleSpace: FlexibleSpaceBar(
        title: Text(manga.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        background: Stack(
          fit: StackFit.expand,
          children: [
            MangaCoverImage(
              imageUrl: manga.coverUrl,
              headers: manga.headers,
              sourceId: manga.sourceId,
              fit: BoxFit.cover,
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Colors.black87],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String? _resolveWorkShareUrl(MangaDetail manga) {
    final raw = manga.sourceUrl?.trim();
    final source = GetIt.instance<SourceRegistry>().get(manga.sourceId);
    final candidate = (raw != null && raw.isNotEmpty)
        ? raw
        : source?.getMangaWebUrl(manga.id);
    if (candidate == null || candidate.trim().isEmpty) return null;

    var uri = Uri.tryParse(candidate.trim());
    if (uri == null) return null;
    if (!uri.hasScheme && candidate.startsWith('//')) {
      uri = Uri.tryParse('https:$candidate');
    } else if (!uri.hasScheme && source?.href != null) {
      final base = Uri.tryParse(source!.href!);
      if (base != null) uri = base.resolveUri(uri);
    }
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return null;
    }
    return uri.toString();
  }

  void _showWorkShareSheet(BuildContext context, MangaDetail manga) {
    final shareUrl = _resolveWorkShareUrl(manga);
    final uri = shareUrl == null ? null : Uri.tryParse(shareUrl);

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('分享作品', style: Theme.of(sheetContext).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                manga.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(sheetContext).textTheme.bodySmall?.copyWith(
                      color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.share_outlined),
                title: const Text('分享到其他应用'),
                subtitle: const Text('打开系统分享面板，可选择微信等已安装应用'),
                enabled: shareUrl != null,
                onTap: shareUrl == null
                    ? null
                    : () async {
                        Navigator.of(sheetContext).pop();
                        try {
                          await Share.share(shareUrl, subject: manga.title);
                        } catch (_) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('系统分享暂不可用，请使用复制链接'),
                              ),
                            );
                          }
                        }
                      },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.copy_outlined),
                title: const Text('复制链接'),
                enabled: shareUrl != null,
                onTap: shareUrl == null
                    ? null
                    : () async {
                        try {
                          await Clipboard.setData(ClipboardData(text: shareUrl));
                          if (sheetContext.mounted) {
                            Navigator.of(sheetContext).pop();
                          }
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('作品链接已复制')),
                            );
                          }
                        } catch (_) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('复制失败，请重试')),
                            );
                          }
                        }
                      },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.open_in_browser_outlined),
                title: const Text('在浏览器打开'),
                subtitle: const Text('使用系统默认浏览器打开作品网页'),
                enabled: uri != null,
                onTap: uri == null
                    ? null
                    : () async {
                        Navigator.of(sheetContext).pop();
                        try {
                          final opened = await launchUrl(
                            uri,
                            mode: LaunchMode.externalApplication,
                          );
                          if (!opened && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('无法打开作品网页')),
                            );
                          }
                        } catch (_) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('无法打开作品网页')),
                            );
                          }
                        }
                      },
              ),
              if (shareUrl == null)
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 4),
                  child: Text(
                    '当前来源没有提供可确认的作品网页链接，暂时无法分享或在浏览器打开。',
                    style: Theme.of(sheetContext).textTheme.bodySmall?.copyWith(
                          color: Theme.of(sheetContext).colorScheme.error,
                        ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInfo(BuildContext context, MangaDetail manga) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (manga.author.isNotEmpty) ...[
                  const Icon(Icons.person, size: 14, color: Colors.grey),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      manga.author,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                _WorkSourceBadge(sourceId: manga.sourceId, compact: true),
                if (manga.workType == WorkType.manga) ...[
                  const SizedBox(width: 8),
                  _StatusBadge(status: manga.status),
                ],
              ],
            ),
            const SizedBox(height: 8),
            if (manga.tags.isNotEmpty)
              _InteractiveTagSection(tags: manga.tags),
            if (manga.description != null) ...[
              const SizedBox(height: 12),
              Text(
                manga.description!,
                style: Theme.of(context).textTheme.bodySmall,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            const SizedBox(height: 16),
            _AiMetadataSection(manga: manga),
            _AlternativeSourcesList(
              sourceId: manga.sourceId,
              mangaId: manga.id,
              currentWork: manga.toSummary(),
            ),
            _ReadButton(manga: manga),
          ],
        ),
      ),
    );
  }

  Widget _buildChapterHeader(BuildContext context, DetailState state) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Text(
              '${state.manga?.workType == WorkType.illustration ? '作品图片' : '章节列表'} (${state.chapters.length})',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const Spacer(),
            // Download all button
            BlocBuilder<DownloadCubit, DownloadState>(
              builder: (context, downloadState) {
                final isDownloading = downloadState.activeChapterId != null;
                return IconButton(
                  icon: Icon(
                    isDownloading ? Icons.downloading : Icons.download_outlined,
                    size: 18,
                  ),
                  onPressed: isDownloading
                      ? () => context.read<DownloadCubit>().cancelDownload()
                      : () => _showDownloadAllDialog(context, state.chapters),
                  tooltip: isDownloading ? '取消下载' : '下载全部',
                );
              },
            ),
            IconButton(
              icon: Icon(
                state.chaptersReversed ? Icons.arrow_upward : Icons.arrow_downward,
                size: 18,
              ),
              onPressed: () => context.read<DetailCubit>().toggleSortOrder(),
              tooltip: '排序',
            ),
          ],
        ),
      ),
    );
  }

  void _showDownloadAllDialog(BuildContext context, List<ChapterItem> chapters) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(chapters.any((chapter) => chapter.id == 'artwork')
            ? '下载作品图片'
            : '下载全部章节'),
        content: Text(chapters.any((chapter) => chapter.id == 'artwork')
            ? '确定下载作品原图？'
            : '确定下载全部 ${chapters.length} 个章节？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              context.read<DownloadCubit>().downloadMultiple(chapters);
            },
            child: const Text('下载'),
          ),
        ],
      ),
    );
  }

  Widget _buildChapterGrid(BuildContext context, DetailState state) {
    final chapters = state.displayChapters;
    if (state.chaptersLoading && chapters.isEmpty) {
      return const SliverFillRemaining(
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (chapters.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.menu_book_outlined,
                size: 48,
                color: Theme.of(context).disabledColor,
              ),
              const SizedBox(height: 12),
              Text(
                '暂无章节',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).hintColor,
                    ),
              ),
            ],
          ),
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 200,
          childAspectRatio: 3,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final chapter = chapters[index];
            final cubit = context.read<DetailCubit>();
            return BlocBuilder<DownloadCubit, DownloadState>(
              buildWhen: (prev, curr) =>
                  prev.chapters[chapter.id] != curr.chapters[chapter.id] ||
                  (curr.activeChapterId == chapter.id &&
                      prev.activeProgress != curr.activeProgress),
              builder: (context, downloadState) {
                final status = downloadState.chapters[chapter.id] ??
                    ChapterDownloadStatus.none;
                return _ChapterTile(
                  chapter: chapter,
                  downloadStatus: status,
                  isRead: cubit.state.readChapterIds.contains(chapter.id),
                  progress: downloadState.activeChapterId == chapter.id
                      ? downloadState.activeProgress
                      : null,
                  total: downloadState.activeChapterId == chapter.id
                      ? downloadState.activeTotal
                      : null,
                  onTap: () {
                    final work = cubit.state.manga;
                    if (work?.workType == WorkType.illustration &&
                        work!.artworkImages.isNotEmpty) {
                      context.push(
                        AppRoutes.artworkViewerPath(cubit.sourceId, cubit.mangaId),
                        extra: <String, dynamic>{
                          'title': work.title,
                          'images': work.artworkImages,
                          'coverUrl': work.coverUrl,
                          'initialIndex': 0,
                        },
                      );
                    } else {
                      context.push(
                        AppRoutes.readerPath(cubit.sourceId, cubit.mangaId, chapter.id),
                        extra: <String, dynamic>{
                          'chapterList': cubit.state.chapters,
                          'initialPage': 0,
                          'mangaTitle': work?.title ?? '',
                          'coverUrl': work?.coverUrl ?? '',
                        },
                      );
                    }
                  },
                  onLongPress: () => _showChapterActions(context, chapter, status),
                );
              },
            );
          },
          childCount: chapters.length,
        ),
      ),
    );
  }

  /// Shows an error banner with a retry button when the most recent
  /// chapter-list page fetch (initial or "load more") failed. Successfully
  /// loaded chapters from earlier pages are preserved and still shown by
  /// `_buildChapterGrid` above this banner.
  Widget _buildChaptersErrorBanner(BuildContext context, DetailState state) {
    if (state.chaptersError == null || state.chaptersLoading) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.errorContainer,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(
                Icons.error_outline,
                color: Theme.of(context).colorScheme.onErrorContainer,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '章节加载失败，可能是网络问题',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => context.read<DetailCubit>().loadMoreChapters(),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showChapterActions(
    BuildContext context,
    ChapterItem chapter,
    ChapterDownloadStatus status,
  ) {
    // For a paused/partiallyFailed chapter, the primary download tile must
    // resume/retry the existing DownloadManager task instead of calling
    // downloadChapter() -> addTask(), which silently no-ops (returns false)
    // for a task that already exists in a non-failed status, giving the
    // user zero feedback on tap. The DownloadDrawer already exposes
    // resume/retry, but users may not think to open it from here.
    showModalBottomSheet(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.download),
              title: Text(switch (status) {
                ChapterDownloadStatus.paused => '恢复下载',
                ChapterDownloadStatus.partiallyFailed => '重试',
                _ => '下载此章节',
              }),
              enabled: status != ChapterDownloadStatus.cached &&
                  status != ChapterDownloadStatus.downloading,
              onTap: () {
                Navigator.pop(sheetContext);
                final downloadCubit = context.read<DownloadCubit>();
                switch (status) {
                  case ChapterDownloadStatus.paused:
                    downloadCubit.resumeChapter(chapter.id);
                  case ChapterDownloadStatus.partiallyFailed:
                    downloadCubit.retryChapter(chapter.id);
                  default:
                    downloadCubit.downloadChapter(chapter);
                }
              },
            ),
            if (status == ChapterDownloadStatus.cached)
              ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.red),
                title: const Text('删除缓存', style: TextStyle(color: Colors.red)),
                onTap: () {
                  Navigator.pop(sheetContext);
                  final cubit = context.read<DetailCubit>();
                  GetIt.instance<ChapterCacheService>().deleteChapter(
                    cubit.sourceId,
                    cubit.mangaId,
                    chapter.id,
                  );
                  // Re-check cache status
                  context
                      .read<DownloadCubit>()
                      .checkCachedChapters(cubit.state.chapters);
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _ChapterTile extends StatelessWidget {
  final ChapterItem chapter;
  final ChapterDownloadStatus downloadStatus;
  final int? progress;
  final int? total;
  final bool isRead;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _ChapterTile({
    required this.chapter,
    required this.downloadStatus,
    this.progress,
    this.total,
    this.isRead = false,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: isRead
          ? colorScheme.surfaceContainerHighest.withValues(alpha: 0.5)
          : colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Stack(
          children: [
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  chapter.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: isRead
                        ? colorScheme.onSurface.withValues(alpha: 0.5)
                        : null,
                  ),
                ),
              ),
            ),
            // Download status indicator
            Positioned(
              top: 4,
              right: 4,
              child: _buildStatusIcon(),
            ),
            // Read indicator
            if (isRead)
              Positioned(
                bottom: 4,
                left: 4,
                child: Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colorScheme.primary.withValues(alpha: 0.7),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusIcon() {
    switch (downloadStatus) {
      case ChapterDownloadStatus.none:
      case ChapterDownloadStatus.failed:
        return const SizedBox.shrink();
      case ChapterDownloadStatus.queued:
        return const Icon(Icons.hourglass_empty, size: 12, color: Colors.orange);
      case ChapterDownloadStatus.downloading:
        if (progress != null && total != null && total! > 0) {
          return SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
              value: progress! / total!,
              strokeWidth: 2,
              color: Colors.blue,
            ),
          );
        }
        return const SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.blue),
        );
      case ChapterDownloadStatus.cached:
        return const Icon(Icons.check_circle, size: 14, color: Colors.green);
      case ChapterDownloadStatus.paused:
        return const Icon(Icons.pause_circle_outline, size: 14, color: Colors.grey);
      case ChapterDownloadStatus.partiallyFailed:
        return const Icon(Icons.error_outline, size: 14, color: Colors.orange);
    }
  }
}

class _ReadButton extends StatefulWidget {
  final MangaDetail manga;
  const _ReadButton({required this.manga});

  @override
  State<_ReadButton> createState() => _ReadButtonState();
}

class _ReadButtonState extends State<_ReadButton> {
  Map<String, dynamic>? _progress;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _loadProgress();
  }

  Future<void> _loadProgress() async {
    final cubit = context.read<DetailCubit>();
    final progress = await GetIt.instance<ReadingHistoryStore>()
        .getProgress(cubit.sourceId, cubit.mangaId);
    if (mounted) {
      setState(() {
        _progress = progress;
        _loaded = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<DetailCubit>();
    final hasProgress = _loaded && _progress != null;
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: () {
          if (widget.manga.workType == WorkType.illustration &&
              widget.manga.artworkImages.isNotEmpty) {
            context.push(
              AppRoutes.artworkViewerPath(cubit.sourceId, cubit.mangaId),
              extra: <String, dynamic>{
                'title': widget.manga.title,
                'images': widget.manga.artworkImages,
                'coverUrl': widget.manga.coverUrl,
                'initialIndex': (_progress?['page'] as num?)?.toInt() ?? 0,
              },
            );
            return;
          }
          String chapterId;
          int initialPage;
          if (hasProgress) {
            chapterId = _progress!['chapterId'] as String;
            initialPage = (_progress!['page'] as num?)?.toInt() ?? 0;
          } else if (cubit.state.chapters.isNotEmpty) {
            chapterId = cubit.state.chapters.first.id;
            initialPage = 0;
          } else {
            // Fallback for single-chapter manga with no explicit chapter list
            chapterId = cubit.mangaId;
            initialPage = 0;
          }
          context.push(
            AppRoutes.readerPath(cubit.sourceId, cubit.mangaId, chapterId),
            extra: <String, dynamic>{
              'chapterList': cubit.state.chapters.isNotEmpty
                  ? cubit.state.chapters
                  : [ChapterItem(id: chapterId, mangaId: cubit.mangaId, title: '开始阅读', href: '')],
              'initialPage': initialPage,
              'mangaTitle': cubit.state.manga?.title ?? '',
              'coverUrl': cubit.state.manga?.coverUrl ?? '',
            },
          );
        },
        icon: Icon(hasProgress ? Icons.play_circle_outline : Icons.play_arrow),
        label: Text(widget.manga.workType == WorkType.illustration
            ? (hasProgress ? '继续浏览' : '浏览作品')
            : (hasProgress ? '继续阅读' : '开始阅读')),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final MangaStatus status;
  const _StatusBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      MangaStatus.ongoing => ('连载中', Colors.green),
      MangaStatus.completed => ('已完结', Colors.blue),
      MangaStatus.unknown => ('未知', Colors.grey),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(label, style: TextStyle(fontSize: 10, color: color)),
    );
  }
}

/// Self-contained AI metadata block shown on the detail page.
///
/// On mount it reads any cached [AiMetadata] for this work from
/// [AiMetadataStore]. When AI is configured (via the AI settings page) it
/// offers an "AI 整理" button that calls [AiService.normalizeMetadata], caches
/// the result permanently, and renders normalized tags / summary / original
/// title. When AI is not usable and there is no cached result, the whole
/// section is hidden.
class _AiMetadataSection extends StatefulWidget {
  const _AiMetadataSection({required this.manga});

  final MangaDetail manga;

  @override
  State<_AiMetadataSection> createState() => _AiMetadataSectionState();
}

class _AiMetadataSectionState extends State<_AiMetadataSection> {
  final AiMetadataStore _store = GetIt.instance<AiMetadataStore>();
  final AiService _ai = GetIt.instance<AiService>();

  bool _loading = true;
  bool _running = false;
  bool _aiUsable = false;
  AiMetadata? _metadata;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final cached =
        await _store.get(widget.manga.sourceId, widget.manga.id);
    final usable = await _ai.isUsable;
    if (!mounted) return;
    setState(() {
      _metadata = cached;
      _aiUsable = usable;
      _loading = false;
    });
  }

  Future<void> _run() async {
    setState(() => _running = true);
    try {
      final result = await _ai.normalizeMetadata(widget.manga);
      if (!mounted) return;
      if (result == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('AI 整理失败，请稍后重试')),
        );
      } else {
        await _store.save(widget.manga.sourceId, widget.manga.id, result);
        if (!mounted) return;
        setState(() => _metadata = result);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('AI 整理失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // While loading, or when AI is unusable and nothing cached, render nothing.
    if (_loading) return const SizedBox.shrink();
    if (!_aiUsable && _metadata == null) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final meta = _metadata;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.auto_awesome, size: 16, color: Colors.deepPurple),
            const SizedBox(width: 6),
            Text(
              'AI 整理',
              style: theme.textTheme.titleSmall?.copyWith(
                color: Colors.deepPurple,
                fontWeight: FontWeight.w600,
              ),
            ),
            const Spacer(),
            if (_aiUsable)
              TextButton.icon(
                onPressed: _running ? null : _run,
                icon: _running
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.auto_fix_high, size: 16),
                label: Text(meta == null ? '生成' : '重新生成'),
              ),
          ],
        ),
        if (meta != null) ...[
          if (meta.originalTitle.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              '原作名：${meta.originalTitle}',
              style: theme.textTheme.bodySmall,
            ),
          ],
          if (meta.normalizedTags.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: meta.normalizedTags
                  .map((tag) => Chip(
                        label: Text(tag, style: const TextStyle(fontSize: 11)),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        backgroundColor:
                            Colors.deepPurple.withValues(alpha: 0.08),
                      ))
                  .toList(),
            ),
          ],
          if (meta.summary.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(meta.summary, style: theme.textTheme.bodySmall),
          ],
        ] else
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '点击“生成”让 AI 归一化标签、提炼简介与原作名。',
              style: theme.textTheme.bodySmall?.copyWith(color: Colors.grey),
            ),
          ),
        const SizedBox(height: 16),
      ],
    );
  }
}

// =============================================================================
// Alternative sources section
// =============================================================================

/// Shows links to the same work on other data sources, discovered via
/// [WorkGroupStore]. Renders nothing if no group is found or if the group
/// has no other members.
///
/// [inErrorState] changes the visual style to fit the centred error layout.
class _AlternativeSourcesList extends StatefulWidget {
  final String sourceId;
  final String mangaId;
  final bool inErrorState;
  final MangaSummary? currentWork;

  const _AlternativeSourcesList({
    required this.sourceId,
    required this.mangaId,
    this.inErrorState = false,
    this.currentWork,
  });

  @override
  State<_AlternativeSourcesList> createState() =>
      _AlternativeSourcesListState();
}

class _AlternativeSourcesListState extends State<_AlternativeSourcesList> {
  final WorkGroupStore _store = GetIt.instance<WorkGroupStore>();
  WorkGroup? _group;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final group =
        await _store.findByMember(widget.sourceId, widget.mangaId);
    if (!mounted) return;
    setState(() {
      _group = group;
      _loading = false;
    });
  }

  Future<void> _manageAssociations(BuildContext context) async {
    final current = widget.currentWork;
    if (current == null) return;
    final favorites = await GetIt.instance<FavoritesStore>().getAll();
    if (!context.mounted) return;
    final candidates = favorites.where((work) =>
      work.workType == current.workType &&
      !(work.sourceId == current.sourceId && work.id == current.id) &&
      work.sourceId != current.sourceId,
    ).toList()
      ..sort((a, b) => a.title.compareTo(b.title));

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final group = _group;
          final linked = group?.members ?? const <WorkGroupMember>[];
          return SizedBox(
            height: MediaQuery.of(sheetContext).size.height * 0.72,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Row(
                    children: [
                      const Icon(Icons.hub_outlined),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '手动管理跨站关联',
                          style: Theme.of(sheetContext).textTheme.titleMedium,
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(sheetContext),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    '当前作品：${current.title}\n只列出其他来源中已经收藏、且内容类型相同的作品。手动关联会优先保留，不会因为标题不同而被自动拆开。',
                    style: Theme.of(sheetContext).textTheme.bodySmall,
                  ),
                ),
                const Divider(),
                Expanded(
                  child: candidates.isEmpty
                      ? const Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('暂时没有可关联的其他来源收藏。\n请先在其他来源收藏同一作品。', textAlign: TextAlign.center),
                          ),
                        )
                      : ListView.builder(
                          itemCount: candidates.length,
                          itemBuilder: (context, index) {
                            final candidate = candidates[index];
                            final isLinked = linked.any((m) =>
                              m.sourceId == candidate.sourceId &&
                              m.mangaId == candidate.id,
                            );
                            final registry = GetIt.instance<SourceRegistry>();
                            final sourceName = registry.get(candidate.sourceId)?.name ?? candidate.sourceId;
                            return ListTile(
                              leading: CircleAvatar(
                                backgroundImage: candidate.coverUrl.isNotEmpty
                                    ? NetworkImage(candidate.coverUrl)
                                    : null,
                                child: candidate.coverUrl.isEmpty
                                    ? const Icon(Icons.image_outlined)
                                    : null,
                              ),
                              title: Text(candidate.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                              subtitle: Text('$sourceName${candidate.author.isNotEmpty ? ' · ${candidate.author}' : ''}'),
                              trailing: isLinked
                                  ? IconButton(
                                      tooltip: '解除关联',
                                      onPressed: () async {
                                        await _store.unlinkMember(candidate.sourceId, candidate.id);
                                        _group = await _store.findByMember(widget.sourceId, widget.mangaId);
                                        if (mounted) setState(() {});
                                        setSheetState(() {});
                                      },
                                      icon: const Icon(Icons.link_off, color: Colors.orange),
                                    )
                                  : IconButton.filledTonal(
                                      tooltip: '关联此作品',
                                      onPressed: () async {
                                        await _store.linkWorks(current, candidate);
                                        _group = await _store.findByMember(widget.sourceId, widget.mangaId);
                                        if (mounted) setState(() {});
                                        setSheetState(() {});
                                      },
                                      icon: const Icon(Icons.link),
                                    ),
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const SizedBox.shrink();
    final group = _group;
    final others = group?.members
            .where((m) =>
                m.sourceId != widget.sourceId || m.mangaId != widget.mangaId)
            .toList() ??
        <WorkGroupMember>[];
    if (others.isEmpty && widget.currentWork == null) return const SizedBox.shrink();

    if (widget.inErrorState) {
      if (others.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Column(
          children: [
            const Text(
              '当前源无法加载，可尝试其他数据源：',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              alignment: WrapAlignment.center,
              children: others.map((m) => _SourceChip(member: m)).toList(),
            ),
          ],
        ),
      );
    }

    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.device_hub, size: 16, color: Colors.teal),
            const SizedBox(width: 6),
            Text(
              '其他数据源',
              style: theme.textTheme.titleSmall?.copyWith(
                color: Colors.teal,
                fontWeight: FontWeight.w600,
              ),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: () => _manageAssociations(context),
              icon: const Icon(Icons.edit_note, size: 16),
              label: const Text('管理关联'),
            ),
          ],
        ),
        if (others.isEmpty)
          Text('尚无关联作品，可以手动添加其他来源的收藏。',
              style: theme.textTheme.bodySmall?.copyWith(color: Colors.grey))
        else
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: others.map((m) => _SourceChip(member: m)).toList(),
          ),
        const SizedBox(height: 16),
      ],
    );
  }
}

class _SourceChip extends StatelessWidget {
  final WorkGroupMember member;

  const _SourceChip({required this.member});

  @override
  Widget build(BuildContext context) {
    // Resolve the human-readable source name from the registry (if available).
    final registry = GetIt.instance<SourceRegistry>();
    final sourceName =
        registry.get(member.sourceId)?.name ?? member.sourceId;

    return ActionChip(
      label: Text(sourceName, style: const TextStyle(fontSize: 11)),
      avatar: const Icon(Icons.open_in_new, size: 14),
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      onPressed: () =>
          context.push(AppRoutes.detailPath(member.sourceId, member.mangaId)),
    );
  }
}



/// Interactive tag cloud used on the work detail page.
/// A normal tap immediately searches one tag. Long-pressing a tag enters
/// multi-select mode; the user can then tap additional tags and search for
/// works that contain every selected tag.
class _InteractiveTagSection extends StatefulWidget {
  final List<String> tags;

  const _InteractiveTagSection({required this.tags});

  @override
  State<_InteractiveTagSection> createState() => _InteractiveTagSectionState();
}

class _InteractiveTagSectionState extends State<_InteractiveTagSection> {
  final Set<String> _selectedTags = <String>{};
  bool _selectionMode = false;

  void _openTagSearch(List<String> tags) {
    final selected = tags
        .map(TagNormalizer.canonicalOrOriginal)
        .where((tag) => tag.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (selected.isEmpty) return;
    context.push(AppRoutes.search, extra: selected);
  }

  void _handleTap(String tag) {
    if (!_selectionMode) {
      _openTagSearch([tag]);
      return;
    }
    setState(() {
      if (!_selectedTags.add(tag)) _selectedTags.remove(tag);
    });
  }

  void _handleLongPress(String tag) {
    HapticFeedback.selectionClick();
    setState(() {
      _selectionMode = true;
      if (!_selectedTags.add(tag)) _selectedTags.remove(tag);
    });
  }

  void _cancelSelection() {
    setState(() {
      _selectionMode = false;
      _selectedTags.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final uniqueTags = widget.tags
        .map((tag) => tag.trim())
        .where((tag) => tag.isNotEmpty)
        .toSet()
        .toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_selectionMode)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '已选择 ${_selectedTags.length} 个标签 · 结果必须同时包含全部标签',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
                TextButton(
                  onPressed: _cancelSelection,
                  child: const Text('取消'),
                ),
                FilledButton.tonal(
                  onPressed: _selectedTags.isEmpty
                      ? null
                      : () => _openTagSearch(_selectedTags.toList()),
                  child: const Text('搜索'),
                ),
              ],
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              '标签 · 点按搜索，长按可多选',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          ),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: uniqueTags.map((tag) {
            final selected = _selectedTags.contains(tag);
            final label = TagNormalizer.canonicalOrOriginal(tag);
            final colors = Theme.of(context).colorScheme;
            return Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => _handleTap(tag),
                onLongPress: () => _handleLongPress(tag),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                  decoration: BoxDecoration(
                    color: selected
                        ? colors.primaryContainer
                        : colors.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: selected ? colors.primary : colors.outlineVariant,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (selected) ...[
                        Icon(Icons.check, size: 13, color: colors.onPrimaryContainer),
                        const SizedBox(width: 4),
                      ],
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 11,
                          color: selected ? colors.onPrimaryContainer : null,
                          fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(growable: false),
        ),
      ],
    );
  }
}

/// Makes the provenance of a work explicit. The sourceId is persisted with
/// every favorite, so the label remains available even if a source plugin is
/// temporarily unavailable or renamed.
class _WorkSourceBadge extends StatelessWidget {
  final String sourceId;
  final bool compact;

  const _WorkSourceBadge({required this.sourceId, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final source = GetIt.instance<SourceRegistry>().get(sourceId);
    final fullName = source?.name.trim();
    final shortName = source?.shortName.trim();
    final label = (shortName != null && shortName.isNotEmpty)
        ? shortName
        : (fullName != null && fullName.isNotEmpty ? fullName : sourceId);
    final colors = Theme.of(context).colorScheme;

    return Tooltip(
      message: fullName != null && fullName.isNotEmpty ? fullName : sourceId,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 6 : 7,
          vertical: compact ? 2 : 3,
        ),
        decoration: BoxDecoration(
          color: colors.secondaryContainer.withValues(alpha: 0.65),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.55)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.public, size: compact ? 11 : 12, color: colors.onSecondaryContainer),
            const SizedBox(width: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: compact ? 9 : 10,
                color: colors.onSecondaryContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
