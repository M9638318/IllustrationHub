import 'dart:io';
import 'package:flutter/material.dart';
import 'package:extended_image/extended_image.dart';

/// Native implementation - loads image from local file system.
/// [onCompleted] allows callers to provide a custom widget for completed state
/// (e.g., for JMC unscrambling). If null, uses default state.completedWidget.
Widget buildFileImage({
  required String path,
  required BoxFit fit,
  required VoidCallback onFailed,
  Widget Function(ExtendedImageState state)? onCompleted,
  bool reserveVerticalSpace = false,
}) {
  Widget loadingPlaceholder() {
    final indicator = const CircularProgressIndicator(strokeWidth: 2);
    if (!reserveVerticalSpace) return Center(child: indicator);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.of(context).size.width;
        return SizedBox(
          width: double.infinity,
          height: (width * 1.4).clamp(180.0, 1800.0).toDouble(),
          child: Center(child: indicator),
        );
      },
    );
  }

  return ExtendedImage.file(
    File(path),
    fit: fit,
    loadStateChanged: (state) {
      switch (state.extendedImageLoadState) {
        case LoadState.loading:
          return loadingPlaceholder();
        case LoadState.completed:
          if (onCompleted != null) {
            return onCompleted(state);
          }
          return state.completedWidget;
        case LoadState.failed:
          onFailed();
          return loadingPlaceholder();
      }
    },
  );
}
