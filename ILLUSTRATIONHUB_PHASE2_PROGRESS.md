# IllustrationHub Phase 2 — First implementation increment

Date: 2026-12-05

## Scope completed in this increment

- Added a shared `WorkType` enum (`manga` / `illustration`). Existing constructors default to `manga`, preserving existing adapters and old saved data.
- Added `ArtworkImage` for source-independent original/preview image URLs, dimensions, file size, MIME type, request headers, and image order.
- Extended `MangaSummary` and `MangaDetail` with work type, source URL, publication time, engagement counts, tags, and illustration image metadata.
- Added JSON conversion for `MangaSummary`; old favorite records without `workType` are read as manga.
- Updated favorite persistence so new metadata is retained when the latest chapter value is updated; favoriting from the detail page now preserves the illustration type, tags, and source URL.
- Added `MangaSource.supportedWorkTypes`; existing adapters report manga by default.
- Updated cross-source work grouping so illustration results can group with other illustration results but cannot be merged into a same-titled manga group. Existing manga group keys remain unchanged.
- Added a read-only Danbooru adapter and registered it in dependency injection (38 total registered sources, up from 37). It supports tag search, safe-by-default rating filters, ranking/date/score/favorite sorting, post detail metadata, and opening the original image through the existing reader/download pipeline.
- Updated small parts of the existing UI to show image counts/illustration labels and use browse wording for illustration details. The overall screen layout is unchanged.
- Updated newest-result sorting to use publication time when available, falling back to update time.

## Current limits

- Pixiv has not yet been integrated. Its current App API flow requires an OAuth/PKCE login and token refresh path; it should not be represented as a working source until that flow and token persistence are implemented.
- Danbooru currently represents each post as one illustration image. Pool-based multi-post works are not yet expanded into a single gallery.
- Illustration browsing currently reuses the existing reader route through a virtual `artwork` chapter. A dedicated multi-image illustration viewer is not yet implemented.
- Danbooru is a mixed-rating source and is hidden behind the existing 18+ source unlock. Its API query defaults to `rating:g` (safe/general).
- Danbooru API docs recommend a unique User-Agent including the user ID and reasonable request throttling. The adapter has a product-specific User-Agent and a 1-second batch delay, but a user-ID setting has not yet been added; this should be addressed before heavy use.
- No live network/device runtime test has been performed in this environment.

## Validation

- Original uploaded ZIP archive integrity: passed before editing.
- Source-level tests added for the new domain model, Danbooru adapter, and preservation of illustration metadata when favoriting from the detail page.
- Static import-path checks across `lib/` and `test/` passed; changed-file delimiter sanity checks passed.
- Flutter/Dart formatting, analyzer, unit tests, APK build, and physical Android testing were not run because neither `flutter` nor `dart` is installed in the execution environment.

## Next implementation steps

1. Add Pixiv OAuth login/token refresh with explicit user-controlled authentication.
2. Add Pixiv single-image and multi-page artwork parsing.
3. Add Danbooru pool support where the API exposes a coherent multi-post sequence.
4. Build a dedicated illustration viewer/gallery while keeping the current manga reader unchanged.
5. Extend unified search filters and result grouping with artwork-specific tags and fields.

# Phase 2 — Second implementation increment (2026-12-05)

## Completed in this increment

- Pixiv source adapter, PKCE external-browser login with app callback, secure token persistence, startup restore, and pre-request access-token refresh.
- Pixiv daily/weekly/monthly ranking, rookie/original ranking, tag search, detail metadata, and single/multi-page illustration image parsing.
- Danbooru Pool search, Pool detail, ordered post expansion, and a serialized ~1 request/second request-start gate.
- Dedicated illustration viewer with full-screen image display, swipe navigation, pinch/pan zoom, page progress/slider, and dimensions. The existing manga reader was not modified.
- Settings now shows “重新授权” after Pixiv has a stored refresh token.
- Added parser tests for Pixiv search/detail and PKCE challenge, plus Danbooru Pool order.

## Updated source count

- 39 registered adapters: 37 original manga adapters + Danbooru + Pixiv.

## Still outstanding

- Live Pixiv login/API verification and Android device build/test.
- Danbooru User-Agent setting containing the user's own Danbooru ID, as requested by current API guidance.
- Representative Pool cover image resolution; pool result cards can use the placeholder before detail is opened.
- Pool query does not apply the visible post rating filter because Danbooru's Pool `post_tags_match` does not support meta-tags.
- Unified advanced global search improvements, a larger multilingual translation dictionary, Windows client, and LAN sync.

The Flutter/Dart SDK is not present in this environment; no claim is made that `dart format`, `flutter analyze`, `flutter test`, or APK compilation passed.

# Phase 2 — Fourth implementation increment (2026-12-05)

## Completed in this increment

- Added original illustration image download into the shared local cache, using bounded parallel requests, retry handling, cancellation, and skip-existing behavior for resume.
- Added illustration gallery tasks to the global download manager; cover/title and ordered image metadata are persisted, pause/resume and restart recovery reuse cached indexes, and completed artwork tasks remain as local-gallery indexes.
- The download drawer can reopen an artwork gallery from its retained task metadata; the viewer checks `artwork/` cache files before falling back to network, enabling offline viewing of downloaded images.
- Added Android system-gallery saving for the current original image through MediaStore on API 29+ and the public Pictures directory on API 24–28.
- Fixed the Android minimum SDK at API 24, matching the project's confirmed device baseline.
- Added an editable local alias dictionary for multilingual tags, integrated at app startup and into backup/restore.
- Added unified bookshelf work-type chips (all / manga / illustration) without splitting the existing favorites store or category system.
- Tightened automatic cross-source matching so same-title results with different known authors do not merge; manga and illustration remain type-separated.
- Added regression tests for artwork task serialization, completed-gallery restart restoration and persistence, local tag aliases, bookshelf type filters, and author mismatch grouping.

## Limits / validation

- Batch artwork downloads remain in the app's cache directory. Saving every image into the public system gallery is not automatic; the viewer saves the currently selected original image on demand.
- Offline reopening is available from the download drawer for retained artwork tasks. Removing the task also removes its local-gallery index; it does not delete the underlying cache files.
- User dictionary entries are aliases, not a complete built-in Japanese/English/Chinese translation database.
- Automatic cross-source matching is intentionally conservative and may miss works where source authors or titles are missing/inconsistent.
- Android MediaStore and legacy permission behavior remain unverified on physical devices.
- No Flutter/Dart SDK is available in the working environment. Static import, XML, and delimiter checks can be performed, but `dart format`, `flutter analyze`, `flutter test`, Android Gradle compilation, and APK build cannot be claimed as passed.

# Phase 2 — Fifth implementation increment (2026-12-05)

## Completed in this increment

- Integrated the user-provided Pixiv Tag Chinese-English Translation Table as an offline SQLite dictionary, plus the paired upstream Danbooru translation database.
- Matched the upstream schemas documented in their READMEs: Pixiv `name/cn_name/en_name/posts/categories`; Danbooru `name/category/cn_name/post_count`.
- Added first-run/manual download and local SQLite import in Settings; staged downloads are signature/schema checked before installation, with a recoverable previous-file backup for interrupted updates.
- Added lazy batch lookup of only tags used in visible search results and current filter values; no full-table in-memory load. The normalized-key cache is bounded at 50,000 entries.
- Normalization precedence is user alias > downloaded dictionaries > built-in fallback > unchanged normalized source tag.
- Hooked dictionary resolution into search filters and detail tags; Japanese/English source tags can now normalize to the upstream Chinese names.
- Added source attribution and both upstream MIT license texts; third-party SQLite database files are downloaded on the device and are not bundled in the source ZIP.
- Added explicit user-managed cross-source associations for favorited works of the same content type, including unlinking and preservation during automatic grouping.
- Added regression tests for dictionary alias precedence/raw tag splitting and manual work-group linking.

## Limits / validation

- Upstream README snapshot on 2026-12-04 03:28 reported 169,445+ Pixiv tags and 340,617+ Danbooru tags; upstream repositories describe daily updates, so counts may change.
- The two DB files are approximately 15 MiB and 24 MiB based on current GitHub blob sizes; initial download requires network, then tag lookup is offline. When GitHub is unreachable, users can download `tag.sqlite` elsewhere and import it.
- SQLite dictionary support is currently Android, iOS, and macOS. The Windows client will need its own SQLite implementation; custom aliases remain available on other platforms.
- Dictionary updates are user-triggered from Settings, not silent background updates.
- If the same normalized key has a different translation in the two databases, Pixiv lookup currently takes precedence; user aliases override both.
- Static import-path, bracket-structure, and `pubspec.yaml` checks passed. No Flutter/Dart SDK is installed in this environment, so `dart format`, `flutter analyze`, `flutter test`, APK compilation, and device validation were not run.
