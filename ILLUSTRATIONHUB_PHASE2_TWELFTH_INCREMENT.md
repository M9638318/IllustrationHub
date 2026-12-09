# IllustrationHub Phase 2 — Twelfth Increment

Version: `1.4.1+19`

## Work sharing

- Added a share action to the upper-right corner of the work detail page.
- Added a system share sheet action that shares the plain work URL (subject is the work title), allowing Android/iOS to offer installed targets such as WeChat when available.
- Added independent copy-link action using the system clipboard.
- Added “Open in browser” using `LaunchMode.externalApplication`, which delegates to the operating system and its configured default browser.
- Added a URL resolver that prefers the source-provided `MangaDetail.sourceUrl`, then asks the source adapter for a browser-safe detail URL.
- The base adapter only reuses normal HTTP GET detail-page URLs; API/JSON/JS/GraphQL endpoints and POST requests are rejected. Several API-only adapters provide explicit public web routes.
- If a source cannot provide a confirmed work URL, sharing/copy/browser actions are disabled and the sheet explains why. No homepage or API endpoint is shared as a fake work link.

## Sources with explicit browser routes

Pixiv and Danbooru use their source URLs from detail metadata. MangaDex, Hitomi, Bazuo, CopyManga, and Manwaye have explicit public routes. Other sources use their normal GET detail webpage URL when it is safe to do so.

## Validation

- ZIP integrity checked after packaging.
- Added `test/data/sources/work_share_url_test.dart`.
- Flutter/Dart tests and Android APK build must be run in an environment with the project's Flutter SDK and native `wasm_run` assets prepared.
