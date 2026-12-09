# IllustrationHub Reader Image Parsing Fix

## What was corrected

The reader uses `MangaRepository.getChapterStream()` rather than the non-streaming `getChapter()` path. The two paths had drifted:

- The stream path did not refresh Hitomi's `gg.js` image-routing data.
- The stream path did not fetch JMComic's `scramble_id` before parsing chapter images.
- The stream path bypassed `FetchPipeline.executeWithFallback()` for its initial chapter request and several pagination/image-page requests. That skipped JMComic domain rotation and Wu55 domain discovery on the reader's main path.
- E-Hentai image-page extraction relied on a strict regular expression requiring a particular attribute order and double quotes. It now uses the HTML DOM parser and supports common lazy-load attributes plus relative URLs.
- `ReaderBloc` treated an empty parser result as the first successful loading batch. It now waits for at least one extracted image; an empty stream completion becomes an actionable error instead of the misleading generic reader state.

## Files changed

- `lib/data/repositories/chapter_image_pipeline.dart`
- `lib/presentation/reader/bloc/reader_bloc.dart`
- `lib/presentation/reader/reader_screen.dart`
- `test/data/repositories/chapter_image_pipeline_hanabi_test.dart`
- `test/presentation/reader/bloc/reader_bloc_test.dart`

## Regression tests added

- Hitomi `gg.js` is requested before the gallery JavaScript.
- JMComic `chapter_view_template` is requested before chapter parsing.
- E-Hentai lazy-loaded image URLs are extracted from image pages.
- Empty `ChapterResult` emissions do not transition the reader into a false successful-loaded state.

## Verification status

The original source ZIP was verified before editing. The resulting source archive is checked with `unzip -t` after packaging. This working environment does not have Flutter or Dart installed, so `dart format`, `flutter analyze`, `flutter test`, and Android APK compilation have not been run here. The added tests must be executed locally with the project's Flutter SDK before treating the change as build-verified.
