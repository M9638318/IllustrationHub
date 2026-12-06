import 'dart:async';
import 'dart:typed_data' show Uint8List;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:comic_reader/domain/entities/entities.dart';
import 'package:comic_reader/presentation/reader/bloc/reader_bloc.dart';
import 'package:comic_reader/presentation/reader/bloc/reader_event.dart';
import 'package:comic_reader/presentation/reader/bloc/reader_state.dart';
import 'manga_image.dart';
import 'manga_image_loader.dart';
import 'translation_badge.dart';
import 'reader_translation_overlay_painter.dart';

/// Vertical scrolling (webtoon-style) manga reader.
/// Images are stacked vertically in a scrollable list.
/// Tap center to toggle controls, scroll to bottom to auto-load next chapter.
class VerticalReader extends StatefulWidget {
  final List<ChapterImage> images;
  final int initialPage;

  const VerticalReader({super.key, required this.images, this.initialPage = 0});

  @override
  State<VerticalReader> createState() => _VerticalReaderState();
}

class _VerticalReaderState extends State<VerticalReader> {
  late final ScrollController _scrollController;

  /// Tracks which page indices have already been prefetched this session,
  /// to avoid re-issuing the same download on every scroll tick.
  final Set<int> _prefetchedIndices = {};

  /// Tracks the last page index dispatched via [PageChanged]/translation
  /// requests, to avoid re-issuing the same events on every scroll tick.
  int? _lastKnownPage;

  /// Render keys let the vertical reader determine the page from the actual
  /// laid-out image bounds. Manga pages have wildly different aspect ratios;
  /// estimating every page as `screenWidth * 1.4` caused page jumps and made
  /// the progress slider drift away from the visible page.
  final Map<int, GlobalKey> _pageKeys = {};
  bool _initialPositionApplied = false;
  bool _isProgrammaticSeek = false;

  GlobalKey _keyForPage(int index) =>
      _pageKeys.putIfAbsent(index, GlobalKey.new);

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_initialPositionApplied && widget.initialPage > 0) {
        _initialPositionApplied = true;
        _seekToPage(widget.initialPage);
      } else {
        _initialPositionApplied = true;
      }
    });
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  /// Jump to a page requested by the bottom progress slider. A rough offset is
  /// used only to make an unbuilt list item enter the lazy-list cache; after
  /// layout, ensureVisible aligns the real image bounds with the viewport.
  void _seekToPage(int page) {
    if (widget.images.isEmpty) return;
    if (!_scrollController.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _seekToPage(page);
      });
      return;
    }

    final safePage = page.clamp(0, widget.images.length - 1);
    _isProgrammaticSeek = true;
    final estimatedImageHeight = MediaQuery.of(context).size.width * 1.4;
    final roughOffset = (safePage * estimatedImageHeight)
        .clamp(0.0, _scrollController.position.maxScrollExtent)
        .toDouble();
    _scrollController.jumpTo(roughOffset);

    _alignPageAfterLayout(safePage);
  }

  void _alignPageAfterLayout(int page, [int attempt = 0]) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final targetContext = _keyForPage(page).currentContext;
      if (targetContext != null) {
        Scrollable.ensureVisible(
          targetContext,
          alignment: 0.5,
          duration: Duration.zero,
          alignmentPolicy: ScrollPositionAlignmentPolicy.explicit,
        );
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _isProgrammaticSeek = false;
          _onScroll();
        });
      } else if (attempt < 6 && _scrollController.hasClients) {
        // The rough offset may land outside the lazy list's cache extent when
        // pages have unusual aspect ratios. Estimate the remaining distance
        // from the closest currently-mounted page, then retry after layout.
        int? nearestIndex;
        for (final entry in _pageKeys.entries) {
          if (entry.value.currentContext?.findRenderObject() is RenderBox) {
            if (nearestIndex == null ||
                (entry.key - page).abs() < (nearestIndex - page).abs()) {
              nearestIndex = entry.key;
            }
          }
        }
        if (nearestIndex != null) {
          final estimatedHeight = MediaQuery.of(context).size.width * 1.4;
          final correctedOffset = (_scrollController.offset +
                  (page - nearestIndex) * estimatedHeight)
              .clamp(0.0, _scrollController.position.maxScrollExtent)
              .toDouble();
          _scrollController.jumpTo(correctedOffset);
        }
        _alignPageAfterLayout(page, attempt + 1);
      } else {
        _isProgrammaticSeek = false;
        _onScroll();
      }
    });
  }

  /// Finds the page whose *actual rendered image rectangle* is closest to the
  /// viewport centre. This avoids deriving page numbers from a fixed guessed
  /// image height, which is incorrect for tall strips, wide pages and mixed
  /// aspect-ratio chapters. Only currently mounted list children have render
  /// objects, so off-screen pages do not add layout work.
  int? _visiblePageAtViewportCenter() {
    if (!_scrollController.hasClients || widget.images.isEmpty) return null;
    final position = _scrollController.position;
    final viewportObject = position.context.storageContext.findRenderObject();
    if (viewportObject is! RenderBox || !viewportObject.hasSize) return null;
    final viewportCenter = viewportObject.localToGlobal(
      Offset(0, position.viewportDimension / 2),
    ).dy;

    int? closestPage;
    double closestDistance = double.infinity;
    for (final entry in _pageKeys.entries) {
      final renderObject = entry.value.currentContext?.findRenderObject();
      if (renderObject is! RenderBox || !renderObject.hasSize) continue;
      final top = renderObject.localToGlobal(Offset.zero).dy;
      final center = top + renderObject.size.height / 2;
      final distance = (center - viewportCenter).abs();
      if (distance < closestDistance) {
        closestDistance = distance;
        closestPage = entry.key;
      }
    }
    return closestPage?.clamp(0, widget.images.length - 1);
  }

  void _onScroll() {
    if (!_scrollController.hasClients || widget.images.isEmpty) return;

    final page = _visiblePageAtViewportCenter();
    if (page != null && !_isProgrammaticSeek) {
      final bloc = context.read<ReaderBloc>();
      final pageChanged = page != _lastKnownPage;
      if (pageChanged) {
        bloc.add(PageChanged(page));
        _lastKnownPage = page;
      }
      _prefetchWindow(page);
      if (pageChanged && bloc.state.translationEnabled) {
        bloc.add(TranslatePageRequested(pageIndex: page));
      }
    }

    final viewportHeight = _scrollController.position.viewportDimension;
    final maxScroll = _scrollController.position.maxScrollExtent;
    if (_scrollController.offset >= maxScroll - viewportHeight * 0.5) {
      final bloc = context.read<ReaderBloc>();
      // maxScrollExtent can temporarily describe only the currently resolved
      // prefix while progressive image URLs are still streaming in.
      if (!bloc.state.isProgressiveLoading &&
          !bloc.state.isAppendingNext &&
          bloc.state.canAppendNext) {
        bloc.add(const AppendNextChapter());
      }
    }
  }

  /// Prefetches the next 2 images' bytes (mirrors horizontal_reader's
  /// `_precacheAdjacent` window size) so they're already in
  /// [ChapterCacheService] by the time the user scrolls to them.
  void _prefetchWindow(int currentPage) {
    final state = context.read<ReaderBloc>().state;
    for (int i = 1; i <= 2; i++) {
      final nextIdx = currentPage + i;
      if (nextIdx >= widget.images.length) continue;
      if (!_prefetchedIndices.add(nextIdx)) continue; // already prefetched
      final image = widget.images[nextIdx];
      unawaited(
        loadAndCacheImageBytes(
          image: image,
          sourceId: state.sourceId,
          mangaId: state.mangaId,
          chapterId: state.chapterId,
          imageIndex: nextIdx,
        ).catchError((Object e) {
          debugPrint('[VerticalReader] Prefetch failed for index $nextIdx: $e');
          return Uint8List(0);
        }),
      );
    }
  }

  void _showTranslationError(
    BuildContext itemContext,
    int pageIndex,
    String? errorMessage,
  ) {
    ScaffoldMessenger.of(itemContext).showSnackBar(
      SnackBar(
        content: Text(errorMessage ?? '翻译失败'),
        action: SnackBarAction(
          label: '重试',
          onPressed: () => itemContext.read<ReaderBloc>().add(
            TranslatePageRetried(pageIndex: pageIndex),
          ),
        ),
      ),
    );
  }

  void _onTap(TapUpDetails details) {
    final screenWidth = MediaQuery.of(context).size.width;
    final x = details.globalPosition.dx;
    final third = screenWidth / 3;

    if (x > third && x < third * 2) {
      // Center tap: toggle controls
      context.read<ReaderBloc>().add(const ToggleControls());
    }
    // Left/right taps do nothing in vertical mode (scroll is primary navigation)
  }

  Future<void> _onRefresh() {
    final completer = Completer<void>();
    final bloc = context.read<ReaderBloc>();
    bloc.add(const RefreshChapter());
    // Listen for state change to complete the future
    late final StreamSubscription sub;
    sub = bloc.stream.listen((state) {
      if (state.status == ReaderStatus.loaded) {
        completer.complete();
        sub.cancel();
      }
    });
    // Timeout after 10 seconds
    Future.delayed(const Duration(seconds: 10), () {
      if (!completer.isCompleted) {
        completer.complete();
        sub.cancel();
      }
    });
    return completer.future;
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<ReaderBloc, ReaderState>(
      listenWhen: (previous, current) =>
          current.seekPage != null && current.seekPage != previous.seekPage,
      listener: (context, state) {
        final targetPage = state.seekPage;
        if (targetPage != null) _seekToPage(targetPage);
      },
      child: GestureDetector(
        onTapUp: _onTap,
        child: BlocBuilder<ReaderBloc, ReaderState>(
          buildWhen: (prev, curr) =>
              prev.isAppendingNext != curr.isAppendingNext ||
              prev.images != curr.images ||
              prev.pageTranslations != curr.pageTranslations,
          builder: (context, state) {
            return RefreshIndicator(
              onRefresh: _onRefresh,
              child: ListView.builder(
                controller: _scrollController,
                itemCount: widget.images.length + (state.isAppendingNext ? 1 : 0),
                padding: EdgeInsets.zero,
                itemBuilder: (context, index) {
                  // Loading indicator at the bottom
                  if (index >= widget.images.length) {
                    return const Padding(
                      padding: EdgeInsets.all(32.0),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  final info =
                      state.pageTranslations[index] ?? PageTranslationInfo.idle;
                  return KeyedSubtree(
                    key: _keyForPage(index),
                    child: SizedBox(
                      width: double.infinity,
                      child: Stack(
                        children: [
                          MangaImage(
                            image: widget.images[index],
                            fit: BoxFit.fitWidth,
                            disableGesture: true,
                            sourceId: state.sourceId,
                            mangaId: state.mangaId,
                            chapterId: state.chapterId,
                            imageIndex: index,
                          ),
                          if (info.status == PageTranslationStatus.done &&
                              info.translation != null &&
                              info.imageSize != null)
                            Positioned.fill(
                              child: IgnorePointer(
                                child: CustomPaint(
                                  painter: ReaderTranslationOverlayPainter(
                                    imageSize: info.imageSize!,
                                    regions: info.translation!.regions,
                                  ),
                                ),
                              ),
                            ),
                          if (info.status == PageTranslationStatus.loading)
                            const Positioned(
                              top: 8,
                              right: 8,
                              child: TranslationBadge.loading(),
                            ),
                          if (info.status == PageTranslationStatus.error)
                            Positioned(
                              top: 8,
                              right: 8,
                              child: TranslationBadge.error(
                                onTap: () => _showTranslationError(
                                  context,
                                  index,
                                  info.errorMessage,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}
