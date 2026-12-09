import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:get_it/get_it.dart';
import 'package:comic_reader/app/router/routes.dart';
import 'package:comic_reader/data/sources/source_registry.dart';
import 'package:comic_reader/presentation/reader/bloc/reader_bloc.dart';
import 'package:comic_reader/presentation/reader/bloc/reader_event.dart';
import 'package:comic_reader/presentation/reader/bloc/reader_state.dart';

/// Transparent overlay with reader controls.
/// Shows a top bar (back button, title) and bottom bar (page slider, chapter nav).
class ReaderControls extends StatelessWidget {
  final ScrollController? verticalScrollController;

  const ReaderControls({super.key, this.verticalScrollController});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ReaderBloc, ReaderState>(
      builder: (context, state) {
        return Column(
          children: [
            // Top bar
            _TopBar(
              title: state.chapterTitle ?? '',
              sourceId: state.sourceId,
              mangaId: state.mangaId,
              chapterId: state.chapterId,
              translationFeatureEnabled: state.translationFeatureEnabled,
              translationEnabled: state.translationEnabled,
              layoutMode: state.layoutMode,
            ),
            const Spacer(),
            // Bottom bar
            _BottomBar(
              currentPage: state.currentPage,
              totalPages: state.totalPages,
              hasPrevious: state.hasPreviousChapter,
              hasNext: state.hasNextChapter,
              layoutMode: state.layoutMode,
              verticalScrollController:
                  state.layoutMode == LayoutMode.vertical
                      ? verticalScrollController
                      : null,
            ),
          ],
        );
      },
    );
  }
}

class _TopBar extends StatelessWidget {
  final String title;
  final String sourceId;
  final String mangaId;
  final String chapterId;
  final bool translationFeatureEnabled;
  final bool translationEnabled;
  final LayoutMode layoutMode;
  const _TopBar({
    required this.title,
    required this.sourceId,
    required this.mangaId,
    required this.chapterId,
    required this.translationFeatureEnabled,
    required this.translationEnabled,
    required this.layoutMode,
  });

  @override
  Widget build(BuildContext context) {
    // Keep the visual gradient out of the gesture arena. A decorated
    // Container can become a hit-test target across its whole painted area,
    // which used to shield the vertical reader underneath the top/bottom
    // controls even when the user started a swipe on an otherwise empty area.
    return Stack(
      children: [
        const Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xCC000000), Color(0x00000000)],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.only(
            top: MediaQuery.of(context).padding.top,
            left: 4,
            right: 16,
            bottom: 12,
          ),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back, color: Colors.white),
                onPressed: () => context.pop(),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              // Translation is available only in vertical mode.
              if (translationFeatureEnabled && layoutMode == LayoutMode.vertical)
                IconButton(
                  icon: Icon(
                    translationEnabled ? Icons.translate : Icons.translate_outlined,
                    color: translationEnabled
                        ? Colors.lightBlueAccent
                        : Colors.white,
                  ),
                  tooltip: translationEnabled ? '关闭翻译' : '翻译本章',
                  onPressed: () => context.read<ReaderBloc>().add(
                    TranslateChapterToggled(enabled: !translationEnabled),
                  ),
                ),
              IconButton(
                icon: const Icon(Icons.open_in_browser, color: Colors.white),
                onPressed: () {
                  final registry = GetIt.instance<SourceRegistry>();
                  final source = registry.get(sourceId);
                  if (source != null) {
                    final url = source.getChapterWebUrl(mangaId, chapterId);
                    if (url != null) {
                      context.push(
                        AppRoutes.webviewPath(sourceId),
                        extra: {'url': url},
                      );
                    }
                  }
                },
                tooltip: '浏览器阅读',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BottomBar extends StatefulWidget {
  final int currentPage;
  final int totalPages;
  final bool hasPrevious;
  final bool hasNext;
  final LayoutMode layoutMode;
  final ScrollController? verticalScrollController;

  const _BottomBar({
    required this.currentPage,
    required this.totalPages,
    required this.hasPrevious,
    required this.hasNext,
    required this.layoutMode,
    this.verticalScrollController,
  });

  @override
  State<_BottomBar> createState() => _BottomBarState();
}

class _BottomBarState extends State<_BottomBar> {
  double? _dragValue;
  bool _isDragging = false;

  @override
  void didUpdateWidget(covariant _BottomBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isDragging && oldWidget.currentPage != widget.currentPage) {
      _dragValue = null;
    }
    if (oldWidget.totalPages != widget.totalPages && _dragValue != null) {
      if (widget.totalPages > 0) {
        _dragValue = _dragValue!.clamp(0, widget.totalPages - 1).toDouble();
      } else {
        _dragValue = null;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<ReaderBloc>();
    final sliderValue = (_dragValue ?? widget.currentPage)
        .clamp(0, widget.totalPages > 0 ? widget.totalPages - 1 : 0)
        .toDouble();
    return Stack(
      children: [
        const Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [Color(0xCC000000), Color(0x00000000)],
                ),
              ),
            ),
          ),
        ),
        GestureDetector(
          // The controls sit above the image list in the Stack. Without their
          // own vertical recognizer, a swipe that starts on the progress rail
          // never reaches the ListView underneath. In vertical mode we forward
          // that drag to the reader's ScrollController; the Slider still owns
          // horizontal scrubbing.
          behavior: HitTestBehavior.opaque,
          onVerticalDragUpdate: widget.verticalScrollController == null
              ? null
              : _forwardVerticalDrag,
          onVerticalDragEnd: widget.verticalScrollController == null
              ? null
              : _finishForwardedVerticalDrag,
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).padding.bottom + 8,
              left: 16,
              right: 16,
              top: 12,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text(
                      '${widget.currentPage + 1} / ${widget.totalPages}',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: Icon(
                        widget.layoutMode == LayoutMode.horizontal
                            ? Icons.view_day_outlined
                            : Icons.view_carousel_outlined,
                        color: Colors.white,
                        size: 20,
                      ),
                      onPressed: () {
                        bloc.add(
                          ChangeLayoutMode(
                            widget.layoutMode == LayoutMode.horizontal
                                ? LayoutMode.vertical
                                : LayoutMode.horizontal,
                          ),
                        );
                      },
                      tooltip: widget.layoutMode == LayoutMode.horizontal
                          ? '切换竖向'
                          : '切换横向',
                    ),
                  ],
                ),
                if (widget.totalPages > 1)
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 2,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 6,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 14,
                      ),
                      activeTrackColor: Colors.white,
                      inactiveTrackColor: Colors.white24,
                      thumbColor: Colors.white,
                    ),
                    child: Slider(
                      value: sliderValue,
                      min: 0,
                      max: (widget.totalPages - 1).toDouble(),
                      // Slider feedback stays local while dragging. Only the
                      // final selected page is sent to the reader.
                      onChanged: (value) => setState(() {
                        _isDragging = true;
                        _dragValue = value;
                      }),
                      onChangeEnd: (value) {
                        setState(() {
                          _isDragging = false;
                          _dragValue = value;
                        });
                        bloc.add(SeekToPage(value.round()));
                      },
                    ),
                  ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton.icon(
                      onPressed: widget.hasPrevious
                          ? () => bloc.add(const LoadPreviousChapter())
                          : null,
                      icon: const Icon(Icons.skip_previous, size: 18),
                      label: const Text('上一话'),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: widget.hasNext
                          ? () => bloc.add(const LoadNextChapter())
                          : null,
                      icon: const Icon(Icons.skip_next, size: 18),
                      label: const Text('下一话'),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _forwardVerticalDrag(DragUpdateDetails details) {
    final controller = widget.verticalScrollController;
    if (controller == null || !controller.hasClients) return;
    final position = controller.position;
    final target = (position.pixels - details.delta.dy)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    if ((target - position.pixels).abs() > 0.1) {
      controller.jumpTo(target);
    }
  }

  void _finishForwardedVerticalDrag(DragEndDetails details) {
    final controller = widget.verticalScrollController;
    final velocity = details.primaryVelocity;
    if (controller == null ||
        !controller.hasClients ||
        velocity == null ||
        velocity.abs() < 100) {
      return;
    }

    // The gesture began in an overlay, so the ListView never owned a native
    // drag activity. Continue the motion with a short, bounded ease-out rather
    // than calling ScrollPosition's protected ballistic API from this widget.
    final position = controller.position;
    final travel = (-velocity * 0.18).clamp(-720.0, 720.0).toDouble();
    final target = (position.pixels + travel)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    if ((target - position.pixels).abs() < 1) return;

    final durationMs = (160 + velocity.abs() / 16)
        .clamp(160, 340)
        .round();
    unawaited(
      controller.animateTo(
        target,
        duration: Duration(milliseconds: durationMs),
        curve: Curves.decelerate,
      ),
    );
  }
}
