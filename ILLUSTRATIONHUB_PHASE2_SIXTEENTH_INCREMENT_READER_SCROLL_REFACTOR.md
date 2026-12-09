# IllustrationHub Phase 2 - Sixteenth Increment

Version: `1.4.1+23`

## Reader scrolling and progress-control fix

This increment keeps the existing reader presentation and reading modes. It does not replace the overall reader UI.

### Changes

1. **Bottom progress rail no longer traps vertical swipes.** In vertical mode the bottom control bar forwards vertical drags to the same `ScrollController` used by the manga `ListView`. Horizontal drags remain assigned to the page progress slider. This covers gestures that begin directly on the progress rail or its surrounding bottom-control area.
2. **Decorative layers ignore pointer input.** Top and bottom gradients and the passive page indicator are visual-only rather than interaction targets.
3. **Scroll work is coalesced per frame.** High-frequency scroll notifications schedule at most one visible-page/anchor geometry pass per frame. The visible geometry is captured once and reused for page progress, translation scheduling, and anchor retention.
4. **Translation changes are isolated per page.** Each page selects only its own `PageTranslationInfo`; a translation status update no longer rebuilds the entire vertical list.
5. **Reader subtree rebuilds are isolated.** The screen now uses separate selectors for content, page indicator, and control visibility. Ordinary `PageChanged` updates refresh the page counter/controls without rebuilding the large `VerticalReader` list.
6. **Page rendering has a `RepaintBoundary`.** This isolates complex manga image/translation painting from unrelated control and state changes.
7. **Shared controller ownership is explicit.** `ReaderScreen` owns the vertical scroll controller and shares it with the vertical reader and bottom controls. `VerticalReader` only disposes controllers it creates itself.

### Regression test

Added:

`test/presentation/reader/widgets/reader_controls_vertical_drag_test.dart`

It verifies that an upward vertical drag beginning on the bottom progress slider changes the reader's scroll offset.

### Verification status

- Source archive integrity: checked after packaging.
- Static source review and delimiter checks: performed.
- Flutter widget test, `flutter analyze`, and APK build: not run in this environment because Flutter and Dart SDK executables are unavailable.
