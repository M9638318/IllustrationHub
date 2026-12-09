import 'dart:async';
import 'dart:typed_data' show Uint8List;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart' show Simulation;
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
///
/// The page tracker deliberately uses only children that intersect the real
/// viewport. The old implementation compared every mounted child (including
/// ListView's off-screen cache area) against a viewport obtained from the
/// Scrollable storage context. On some Flutter layouts that context is not
/// the visible viewport, so a page near the end of the cache could be
/// reported as the current page even while page 4 was on screen.
///
/// Page-height changes are also handled as layout changes, not scroll input.
/// This matters for progressive sources: a short loading placeholder can
/// later become a very tall image and otherwise push the reader several
/// screens forward/backward without the user moving their finger.
class VerticalReader extends StatefulWidget {
  final List<ChapterImage> images;
  final int initialPage;
  final ScrollController? scrollController;

  const VerticalReader({
    super.key,
    required this.images,
    this.initialPage = 0,
    this.scrollController,
  });

  @override
  State<VerticalReader> createState() => _VerticalReaderState();
}

class _VerticalReaderState extends State<VerticalReader> {
  late final ScrollController _scrollController;
  late final bool _ownsScrollController;
  final GlobalKey _viewportKey = GlobalKey();

  /// Render keys for currently/previously mounted list items. The map is
  /// intentionally index-based because chapter images are append-only in
  /// vertical mode.
  final Map<int, GlobalKey> _pageKeys = {};
  final Map<int, double> _measuredPageHeights = {};
  final Set<int> _prefetchedIndices = {};

  int? _lastKnownPage;
  double _lastScrollOffset = 0;
  int _scrollDirection = 0; // -1 = up, 1 = down

  bool _initialPositionApplied = false;
  bool _isSeeking = false;
  bool _isRestoringLayout = false;
  bool _rememberAnchorScheduled = false;
  bool _anchorCorrectionScheduled = false;
  bool _scrollFrameScheduled = false;

  int? _stableAnchorIndex;
  double? _stableAnchorTop;
  int? _pendingAnchorIndex;
  double? _pendingAnchorTop;

  GlobalKey _keyForPage(int index) =>
      _pageKeys.putIfAbsent(index, GlobalKey.new);

  @override
  void initState() {
    super.initState();
    _ownsScrollController = widget.scrollController == null;
    _scrollController = widget.scrollController ?? ScrollController();
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _initialPositionApplied = true;
      if (widget.initialPage > 0) {
        _seekToPage(widget.initialPage);
      } else {
        _onScroll();
        _rememberAnchorAfterFrame();
      }
    });
  }

  @override
  void didUpdateWidget(covariant VerticalReader oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (!identical(oldWidget.images, widget.images)) {
      // Capture the old visible anchor while the old layout geometry is still
      // available. The post-frame correction below cancels any content shift
      // caused by progressive URL resolution or appended pages.
      final anchor = _captureAnchorInfo();
      if (anchor != null) {
        _pendingAnchorIndex = anchor.index;
        _pendingAnchorTop = anchor.topWithinViewport;
      } else {
        _pendingAnchorIndex = _stableAnchorIndex;
        _pendingAnchorTop = _stableAnchorTop;
      }
      _scheduleAnchorCorrection();

      // A progressive source can replace an empty placeholder URL at the same
      // index. Allow that page to be prefetched again now that its URL exists.
      final commonLength = oldWidget.images.length < widget.images.length
          ? oldWidget.images.length
          : widget.images.length;
      for (var i = 0; i < commonLength; i++) {
        if (oldWidget.images[i].url != widget.images[i].url) {
          _prefetchedIndices.remove(i);
        }
      }
      _prefetchedIndices.removeWhere((index) => index >= widget.images.length);
      _measuredPageHeights.removeWhere((index, _) => index >= widget.images.length);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final page = _lastKnownPage;
        if (page != null) _prefetchWindow(page);
      });
    }

    if (!_initialPositionApplied && widget.initialPage > 0 && widget.images.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_initialPositionApplied) {
          _initialPositionApplied = true;
          _seekToPage(widget.initialPage);
        }
      });
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    if (_ownsScrollController) _scrollController.dispose();
    super.dispose();
  }

  Rect? _viewportRect() {
    final renderObject = _viewportKey.currentContext?.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return null;
    final topLeft = renderObject.localToGlobal(Offset.zero);
    return topLeft & renderObject.size;
  }

  Map<int, Rect> _visiblePageRects(Rect viewport) {
    final visible = <int, Rect>{};
    for (final entry in _pageKeys.entries) {
      if (entry.key < 0 || entry.key >= widget.images.length) continue;
      final renderObject = entry.value.currentContext?.findRenderObject();
      if (renderObject is! RenderBox || !renderObject.hasSize) continue;
      final topLeft = renderObject.localToGlobal(Offset.zero);
      final rect = topLeft & renderObject.size;
      if (rect.overlaps(viewport)) {
        visible[entry.key] = rect;
        _measuredPageHeights[entry.key] = renderObject.size.height;
      }
    }
    return visible;
  }

  /// Choose the page crossing a stable reading line (rather than whichever
  /// cached child happens to have the closest centre). A small hysteresis band
  /// prevents tiny reverse movements around a page boundary from rapidly
  /// flipping the page counter back and forth.
  _AnchorInfo? _captureAnchorInfo() {
    if (widget.images.isEmpty) return null;
    final viewport = _viewportRect();
    if (viewport == null || viewport.height <= 0) return null;

    final visible = _visiblePageRects(viewport);
    if (visible.isEmpty) return null;

    final anchorY = viewport.top + viewport.height * 0.42;
    int? candidate;
    double bestDistance = double.infinity;

    for (final entry in visible.entries) {
      final rect = entry.value;
      if (rect.top <= anchorY && rect.bottom >= anchorY) {
        candidate = entry.key;
        break;
      }
      final distance = anchorY < rect.top
          ? rect.top - anchorY
          : anchorY - rect.bottom;
      if (distance < bestDistance) {
        bestDistance = distance;
        candidate = entry.key;
      }
    }

    if (candidate == null) return null;

    final current = _lastKnownPage;
    if (current != null && candidate != current) {
      final currentRect = visible[current];
      final candidateRect = visible[candidate];
      const hysteresis = 22.0;
      if (currentRect != null && candidateRect != null) {
        if (candidate > current && _scrollDirection >= 0) {
          // Moving down: the next page must cross the reading line by a small
          // margin before the page counter advances.
          if (candidateRect.top > anchorY - hysteresis) {
            candidate = current;
          }
        } else if (candidate < current && _scrollDirection <= 0) {
          // Moving up: keep the current page until the previous page clearly
          // re-enters the reading line.
          if (candidateRect.bottom < anchorY + hysteresis) {
            candidate = current;
          }
        }
      }
    }

    final selectedRect = visible[candidate];
    if (selectedRect == null) return null;
    return _AnchorInfo(
      index: candidate,
      topWithinViewport: selectedRect.top - viewport.top,
    );
  }

  /// Coalesce high-frequency ScrollController notifications into one geometry
  /// pass per rendered frame. The old listener walked every mounted page key,
  /// converted each RenderBox to global coordinates, and scheduled follow-up
  /// anchor work for every pointer update. On fast Android devices that meant
  /// doing the same work several times before a single frame was painted.
  void _onScroll() {
    if (!_scrollController.hasClients || _scrollFrameScheduled) return;
    _scrollFrameScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollFrameScheduled = false;
      if (!mounted || !_scrollController.hasClients || widget.images.isEmpty) {
        return;
      }
      _processScrollFrame();
    });
  }

  void _processScrollFrame() {
    final position = _scrollController.position;
    final currentOffset = position.pixels;
    final delta = currentOffset - _lastScrollOffset;
    if (delta.abs() > 0.5) {
      _scrollDirection = delta > 0 ? 1 : -1;
    }
    _lastScrollOffset = currentOffset;

    if (_isSeeking || _isRestoringLayout) return;

    // Capture once and reuse the same visible-page geometry for progress,
    // translation scheduling, and the stable layout anchor.
    final anchor = _captureAnchorInfo();
    if (anchor != null) {
      final page = anchor.index;
      final bloc = context.read<ReaderBloc>();
      final pageChanged = page != _lastKnownPage;
      if (pageChanged) {
        _lastKnownPage = page;
        bloc.add(PageChanged(page));
        if (bloc.state.translationEnabled) {
          bloc.add(TranslatePageRequested(pageIndex: page));
        }
        _prunePageKeys(page);
      }
      // A slider seek can set _lastKnownPage before the next scroll callback;
      // keep prefetch independent from the page-change notification itself.
      _prefetchWindow(page);

      _stableAnchorIndex = anchor.index;
      _stableAnchorTop = anchor.topWithinViewport;

      // Do not infer chapter completion from scroll offset alone. A mistaken
      // page index or temporary placeholder shrink used to trigger this near
      // the beginning of a chapter.
      final currentPage = _lastKnownPage;
      final viewportHeight = position.viewportDimension;
      if (currentPage != null &&
          currentPage >= widget.images.length - 2 &&
          _scrollDirection >= 0 &&
          position.extentAfter <= viewportHeight * 0.8) {
        if (!bloc.state.isProgressiveLoading &&
            !bloc.state.isAppendingNext &&
            bloc.state.canAppendNext) {
          bloc.add(const AppendNextChapter());
        }
      }
    }
  }

  /// Keep the active render-key window bounded for very long chapters. Old
  /// page heights remain cached for slider estimates, but GlobalKeys are only
  /// retained near the visible region or while their widget is still mounted.
  void _prunePageKeys(int currentPage) {
    final staleKeys = _pageKeys.entries
        .where((entry) =>
            entry.value.currentContext == null &&
            (entry.key < currentPage - 12 || entry.key > currentPage + 16))
        .map((entry) => entry.key)
        .toList();
    for (final index in staleKeys) {
      _pageKeys.remove(index);
    }
  }

  void _rememberAnchorAfterFrame() {
    if (_rememberAnchorScheduled) return;
    _rememberAnchorScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _rememberAnchorScheduled = false;
      if (!mounted || _isSeeking || _isRestoringLayout) return;
      final anchor = _captureAnchorInfo();
      if (anchor == null) return;
      _stableAnchorIndex = anchor.index;
      _stableAnchorTop = anchor.topWithinViewport;
      _lastKnownPage ??= anchor.index;
    });
  }

  bool _onPageSizeChanged(SizeChangedLayoutNotification notification) {
    // SizeChangedLayoutNotification is emitted after an image/loading child
    // changes its measured height. Restore the previously visible page to its
    // previous viewport position so the user does not experience a phantom
    // swipe while images are resolving.
    if (_pendingAnchorIndex == null && _stableAnchorIndex != null) {
      _pendingAnchorIndex = _stableAnchorIndex;
      _pendingAnchorTop = _stableAnchorTop;
    }
    _scheduleAnchorCorrection();
    return false;
  }

  void _scheduleAnchorCorrection() {
    if (_anchorCorrectionScheduled) return;
    _anchorCorrectionScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _anchorCorrectionScheduled = false;
      if (!mounted) return;

      final page = _pendingAnchorIndex;
      final oldTop = _pendingAnchorTop;
      _pendingAnchorIndex = null;
      _pendingAnchorTop = null;
      if (page == null || oldTop == null || !_scrollController.hasClients) {
        _rememberAnchorAfterFrame();
        return;
      }

      final key = _pageKeys[page];
      final renderObject = key?.currentContext?.findRenderObject();
      final viewport = _viewportRect();
      if (renderObject is! RenderBox || !renderObject.hasSize || viewport == null) {
        _rememberAnchorAfterFrame();
        return;
      }

      final newTop = renderObject.localToGlobal(Offset.zero).dy - viewport.top;
      final correction = newTop - oldTop;
      if (correction.abs() > 1.0) {
        final position = _scrollController.position;
        final target = (position.pixels + correction)
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble();
        if ((target - position.pixels).abs() > 0.5) {
          _isRestoringLayout = true;
          _scrollController.jumpTo(target);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _isRestoringLayout = false;
            _lastScrollOffset = _scrollController.hasClients
                ? _scrollController.position.pixels
                : 0;
            _onScroll();
          });
          return;
        }
      }
      _rememberAnchorAfterFrame();
    });
  }

  double _averageMeasuredPageHeight() {
    final values = _measuredPageHeights.values
        .where((height) => height.isFinite && height > 40)
        .toList()
      ..sort();
    if (values.isEmpty) {
      return MediaQuery.of(context).size.width * 1.4;
    }
    // Median is less affected by occasional very tall webtoon strips.
    final middle = values.length ~/ 2;
    final median = values.length.isOdd
        ? values[middle]
        : (values[middle - 1] + values[middle]) / 2;
    return median.clamp(120.0, MediaQuery.of(context).size.height * 4).toDouble();
  }

  double _estimatedDistance(int fromPage, int toPage) {
    if (fromPage == toPage) return 0;
    final average = _averageMeasuredPageHeight();
    final start = fromPage < toPage ? fromPage : toPage;
    final end = fromPage < toPage ? toPage : fromPage;
    var distance = 0.0;
    for (var i = start; i < end; i++) {
      distance += _measuredPageHeights[i] ?? average;
    }
    return fromPage < toPage ? distance : -distance;
  }

  double _estimatedOffsetForPage(int page) {
    final safePage = page.clamp(0, widget.images.length - 1).toInt();
    return _estimatedDistance(0, safePage);
  }

  int? _nearestMountedPage(int targetPage) {
    int? nearest;
    for (final entry in _pageKeys.entries) {
      if (entry.value.currentContext?.findRenderObject() is! RenderBox) continue;
      if (nearest == null ||
          (entry.key - targetPage).abs() < (nearest - targetPage).abs()) {
        nearest = entry.key;
      }
    }
    return nearest;
  }

  /// Slider seeking uses measured page heights whenever available and a
  /// rolling median for pages not yet laid out. It then corrects against the
  /// actual target RenderBox; it no longer assumes every page is exactly
  /// `screenWidth * 1.4` high.
  void _seekToPage(int page) {
    if (widget.images.isEmpty) return;
    if (!_scrollController.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _seekToPage(page);
      });
      return;
    }

    final safePage = page.clamp(0, widget.images.length - 1).toInt();
    _isSeeking = true;
    _scrollDirection = 0;
    final position = _scrollController.position;
    final targetOffset = _estimatedOffsetForPage(safePage)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    _scrollController.jumpTo(targetOffset);
    _alignPageAfterLayout(safePage);
  }

  void _alignPageAfterLayout(int page, [int attempt = 0]) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final targetContext = _keyForPage(page).currentContext;
      if (targetContext != null) {
        Scrollable.ensureVisible(
          targetContext,
          alignment: 0.42,
          duration: Duration.zero,
          alignmentPolicy: ScrollPositionAlignmentPolicy.explicit,
        );
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _isSeeking = false;
          _lastKnownPage = page;
          _lastScrollOffset = _scrollController.hasClients
              ? _scrollController.position.pixels
              : 0;
          _onScroll();
          _rememberAnchorAfterFrame();
        });
      } else if (attempt < 10 && _scrollController.hasClients) {
        final nearest = _nearestMountedPage(page);
        if (nearest != null) {
          final delta = _estimatedDistance(nearest, page);
          final position = _scrollController.position;
          final correctedOffset = (position.pixels + delta)
              .clamp(position.minScrollExtent, position.maxScrollExtent)
              .toDouble();
          if ((correctedOffset - position.pixels).abs() > 1) {
            _scrollController.jumpTo(correctedOffset);
          }
        }
        _alignPageAfterLayout(page, attempt + 1);
      } else {
        _isSeeking = false;
        _onScroll();
      }
    });
  }

  /// Prefetches the next two resolved images. Empty progressive placeholders
  /// must not be marked as prefetched, or they would never be retried after
  /// their URL arrives in a later stream emission.
  void _prefetchWindow(int currentPage) {
    final state = context.read<ReaderBloc>().state;
    for (var i = 1; i <= 2; i++) {
      final nextIndex = currentPage + i;
      if (nextIndex >= widget.images.length) continue;
      final image = widget.images[nextIndex];
      if (image.url.isEmpty || !_prefetchedIndices.add(nextIndex)) continue;
      unawaited(
        loadAndCacheImageBytes(
          image: image,
          sourceId: state.sourceId,
          mangaId: state.mangaId,
          chapterId: state.chapterId,
          imageIndex: nextIndex,
        ).catchError((Object error) {
          _prefetchedIndices.remove(nextIndex);
          debugPrint('[VerticalReader] Prefetch failed for index $nextIndex: $error');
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
      context.read<ReaderBloc>().add(const ToggleControls());
    }
  }

  Future<void> _onRefresh() {
    final completer = Completer<void>();
    final bloc = context.read<ReaderBloc>();
    bloc.add(const RefreshChapter());
    late final StreamSubscription sub;
    sub = bloc.stream.listen((state) {
      if (state.status == ReaderStatus.loaded) {
        if (!completer.isCompleted) completer.complete();
        sub.cancel();
      }
    });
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
        child: SizedBox.expand(
          key: _viewportKey,
          child: BlocBuilder<ReaderBloc, ReaderState>(
            buildWhen: (previous, current) =>
                previous.isAppendingNext != current.isAppendingNext ||
                previous.images != current.images,
            builder: (context, state) {
              return NotificationListener<SizeChangedLayoutNotification>(
                onNotification: _onPageSizeChanged,
                child: RefreshIndicator(
                  onRefresh: _onRefresh,
                  child: ListView.builder(
                    controller: _scrollController,
                    physics: const _GentleVerticalScrollPhysics(),
                    itemCount: widget.images.length + (state.isAppendingNext ? 1 : 0),
                    padding: EdgeInsets.zero,
                    itemBuilder: (context, index) {
                      if (index >= widget.images.length) {
                        return const Padding(
                          padding: EdgeInsets.all(32.0),
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }
                      return KeyedSubtree(
                        key: _keyForPage(index),
                        child: SizeChangedLayoutNotifier(
                          child: RepaintBoundary(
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
                                  BlocSelector<
                                    ReaderBloc,
                                    ReaderState,
                                    ({PageTranslationInfo info, bool enabled})
                                  >(
                                    selector: (readerState) => (
                                      info: readerState.pageTranslations[index] ??
                                          PageTranslationInfo.idle,
                                      enabled: readerState.translationEnabled,
                                    ),
                                    builder: (context, selection) {
                                      if (!selection.enabled) {
                                        return const SizedBox.shrink();
                                      }
                                      final info = selection.info;
                                      if (info.status == PageTranslationStatus.done &&
                                          info.translation != null &&
                                          info.imageSize != null) {
                                        return Positioned.fill(
                                          child: IgnorePointer(
                                            child: CustomPaint(
                                              painter: ReaderTranslationOverlayPainter(
                                                imageSize: info.imageSize!,
                                                regions: info.translation!.regions,
                                              ),
                                            ),
                                          ),
                                        );
                                      }
                                      if (info.status == PageTranslationStatus.loading) {
                                        return const Positioned(
                                          top: 8,
                                          right: 8,
                                          child: TranslationBadge.loading(),
                                        );
                                      }
                                      if (info.status == PageTranslationStatus.error) {
                                        return Positioned(
                                          top: 8,
                                          right: 8,
                                          child: TranslationBadge.error(
                                            onTap: () => _showTranslationError(
                                              context,
                                              index,
                                              info.errorMessage,
                                            ),
                                          ),
                                        );
                                      }
                                      return const SizedBox.shrink();
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _AnchorInfo {
  final int index;
  final double topWithinViewport;

  const _AnchorInfo({required this.index, required this.topWithinViewport});
}

/// Lower fling energy without slowing direct finger-driven movement. This
/// makes short, accidental flicks less likely to coast across many manga
/// pages, while ordinary dragging remains one-to-one with the finger.
class _GentleVerticalScrollPhysics extends ClampingScrollPhysics {
  const _GentleVerticalScrollPhysics({super.parent});

  @override
  _GentleVerticalScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return _GentleVerticalScrollPhysics(parent: buildParent(ancestor));
  }

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    final cappedVelocity = velocity.clamp(-3200.0, 3200.0).toDouble();
    return super.createBallisticSimulation(position, cappedVelocity * 0.62);
  }
}
