import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:flutter/services.dart';
import 'package:comic_reader/data/local/artwork_gallery_saver.dart';
import 'package:comic_reader/data/local/chapter_cache_service.dart';
import 'package:comic_reader/data/local/download_manager.dart';
import 'package:comic_reader/data/local/reading_history_store.dart';
import 'package:comic_reader/domain/entities/entities.dart';

/// Full-screen viewer for one or more illustration images. The manga reader
/// remains untouched; this route is used only for WorkType.illustration.
class ArtworkViewerScreen extends StatefulWidget {
  final String title;
  final List<ArtworkImage> images;
  final String sourceId;
  final String mangaId;
  final String coverUrl;
  final int initialIndex;

  const ArtworkViewerScreen({
    super.key,
    required this.title,
    required this.images,
    this.sourceId = '',
    this.mangaId = '',
    this.coverUrl = '',
    this.initialIndex = 0,
  });

  @override
  State<ArtworkViewerScreen> createState() => _ArtworkViewerScreenState();
}

class _ArtworkViewerScreenState extends State<ArtworkViewerScreen> {
  late final PageController _pageController;
  int _index = 0;
  bool _showChrome = true;
  bool _savingCurrent = false;
  bool _queueingAll = false;
  final Map<int, Future<String?>> _cachePathFutures = {};

  @override
  void initState() {
    super.initState();
    _index = widget.images.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, widget.images.length - 1).toInt();
    _pageController = PageController(initialPage: _index);
    if (widget.sourceId.isNotEmpty && widget.mangaId.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_recordProgress());
      });
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<String?> _cachedImagePath(int index) {
    return _cachePathFutures.putIfAbsent(
      index,
      () => GetIt.instance<ChapterCacheService>().getImageFile(
        widget.sourceId,
        widget.mangaId,
        'artwork',
        index,
      ),
    );
  }

  Widget _buildArtworkImage(ArtworkImage image, int index) {
    return FutureBuilder<String?>(
      future: _cachedImagePath(index),
      builder: (context, snapshot) {
        final localPath = snapshot.data;
        if (snapshot.connectionState == ConnectionState.done &&
            localPath != null) {
          return Image.file(
            File(localPath),
            fit: BoxFit.contain,
            width: double.infinity,
            errorBuilder: (_, error, __) => _imageError(error),
          );
        }
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(
            child: CircularProgressIndicator(color: Colors.white70),
          );
        }
        return Image.network(
          image.imageUrl,
          headers: image.headers,
          fit: BoxFit.contain,
          width: double.infinity,
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            final total = progress.expectedTotalBytes;
            final value = total == null || total == 0
                ? null
                : progress.cumulativeBytesLoaded / total;
            return Center(
              child: CircularProgressIndicator(
                value: value,
                color: Colors.white70,
              ),
            );
          },
          errorBuilder: (_, error, __) => _imageError(error),
        );
      },
    );
  }

  Widget _imageError(Object error) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.broken_image_outlined,
                color: Colors.white54, size: 44),
            const SizedBox(height: 12),
            const Text('图片加载失败', style: TextStyle(color: Colors.white70)),
            const SizedBox(height: 6),
            Text(
              '$error',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white38, fontSize: 10),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _saveCurrentToGallery() async {
    if (_savingCurrent || widget.sourceId.isEmpty || widget.mangaId.isEmpty) {
      return;
    }
    setState(() => _savingCurrent = true);
    try {
      final image = widget.images[_index];
      final cache = GetIt.instance<ChapterCacheService>();
      final result = await cache.downloadArtworkImages(
        sourceId: widget.sourceId,
        mangaId: widget.mangaId,
        images: [image],
        startIndex: _index,
      );
      if (result.cancelled || result.failedImageIndexes.isNotEmpty) {
        throw StateError('原图下载失败');
      }
      final path = await cache.getImageFile(
        widget.sourceId, widget.mangaId, 'artwork', _index,
      );
      if (path == null) throw StateError('原图没有写入本地缓存');
      final dot = path.lastIndexOf('.');
      final extension = dot >= 0 ? path.substring(dot + 1).toLowerCase() : 'jpg';
      final mimeType = image.mimeType ?? switch (extension) {
        'png' => 'image/png',
        'webp' => 'image/webp',
        'gif' => 'image/gif',
        'avif' => 'image/avif',
        _ => 'image/jpeg',
      };
      final safeTitle = widget.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final saved = await ArtworkGallerySaver.saveFile(
        path: path,
        displayName: '${safeTitle}_${_index + 1}_${DateTime.now().millisecondsSinceEpoch}.$extension',
        mimeType: mimeType,
      );
      _showMessage('原图已保存到系统相册：$saved');
    } on PlatformException catch (error) {
      _showMessage('保存失败：${error.message ?? error.code}');
    } catch (error) {
      _showMessage('保存失败：$error');
    } finally {
      if (mounted) setState(() => _savingCurrent = false);
    }
  }

  Future<void> _queueAllOriginals() async {
    if (_queueingAll || widget.sourceId.isEmpty || widget.mangaId.isEmpty) {
      return;
    }
    setState(() => _queueingAll = true);
    try {
      final added = await GetIt.instance<DownloadManager>().addArtworkTask(
        sourceId: widget.sourceId,
        mangaId: widget.mangaId,
        mangaTitle: widget.title,
        images: widget.images,
        coverUrl: widget.coverUrl,
      );
      _showMessage(added ? '已将 ${widget.images.length} 张原图加入下载队列' : '该作品已在下载队列中');
    } catch (error) {
      _showMessage('加入下载队列失败：$error');
    } finally {
      if (mounted) setState(() => _queueingAll = false);
    }
  }

  Future<void> _recordProgress() async {
    if (widget.sourceId.isEmpty || widget.mangaId.isEmpty || widget.images.isEmpty) {
      return;
    }
    try {
      final store = GetIt.instance<ReadingHistoryStore>();
      await store.saveProgress(widget.sourceId, widget.mangaId, 'artwork', _index);
      await store.addHistory(HistoryEntry(
        sourceId: widget.sourceId,
        mangaId: widget.mangaId,
        mangaTitle: widget.title,
        coverUrl: widget.coverUrl,
        chapterId: 'artwork',
        chapterTitle: '第${_index + 1}张图片',
        page: _index,
        timestamp: DateTime.now().toIso8601String(),
        workType: WorkType.illustration,
      ));
    } catch (error) {
      debugPrint('[artwork-viewer] 保存浏览进度失败: $error');
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.images.isEmpty) {
      return Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
        body: const Center(
          child: Text('没有可显示的图片', style: TextStyle(color: Colors.white70)),
        ),
      );
    }
    final current = widget.images[_index];
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          PageView.builder(
            controller: _pageController,
            itemCount: widget.images.length,
            onPageChanged: (index) {
              setState(() => _index = index);
              unawaited(_recordProgress());
            },
            itemBuilder: (context, index) {
              final image = widget.images[index];
              return GestureDetector(
                onTap: () => setState(() => _showChrome = !_showChrome),
                child: Center(
                  child: InteractiveViewer(
                    minScale: 1,
                    maxScale: 5,
                    panEnabled: true,
                    scaleEnabled: true,
                    child: _buildArtworkImage(image, index),
                  ),
                ),
              );
            },
          ),
          if (_showChrome)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Container(
                  color: Colors.black54,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.arrow_back, color: Colors.white),
                      ),
                      Expanded(
                        child: Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                      Text(
                        '${_index + 1}/${widget.images.length}',
                        style: const TextStyle(color: Colors.white70),
                      ),
                      if (ArtworkGallerySaver.isSupported)
                        IconButton(
                          onPressed: _savingCurrent ? null : _saveCurrentToGallery,
                          tooltip: '保存当前原图',
                          icon: _savingCurrent
                              ? const SizedBox(
                                  width: 18, height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(Icons.save_alt, color: Colors.white),
                        ),
                      IconButton(
                        onPressed: _queueingAll ? null : _queueAllOriginals,
                        tooltip: '下载整组原图',
                        icon: _queueingAll
                            ? const SizedBox(
                                width: 18, height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.download, color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_showChrome && widget.images.length > 1)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: SafeArea(
                top: false,
                child: Container(
                  color: Colors.black54,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: _index > 0
                            ? () => _pageController.previousPage(
                                  duration: const Duration(milliseconds: 180),
                                  curve: Curves.easeOut,
                                )
                            : null,
                        color: Colors.white,
                        disabledColor: Colors.white24,
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Expanded(
                        child: Slider(
                          value: _index.toDouble(),
                          min: 0,
                          max: (widget.images.length - 1).toDouble(),
                          divisions: widget.images.length - 1,
                          onChanged: (value) => _pageController.jumpToPage(value.round()),
                        ),
                      ),
                      IconButton(
                        onPressed: _index < widget.images.length - 1
                            ? () => _pageController.nextPage(
                                  duration: const Duration(milliseconds: 180),
                                  curve: Curves.easeOut,
                                )
                            : null,
                        color: Colors.white,
                        disabledColor: Colors.white24,
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_showChrome && (current.width != null || current.height != null))
            Positioned(
              bottom: widget.images.length > 1 ? 62 : 16,
              right: 12,
              child: SafeArea(
                top: false,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Text(
                      '${current.width ?? '?'} × ${current.height ?? '?'}',
                      style: const TextStyle(color: Colors.white60, fontSize: 11),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
