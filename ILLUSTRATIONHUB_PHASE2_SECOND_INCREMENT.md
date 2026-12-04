# IllustrationHub Phase 2 — Second implementation increment

Date: 2026-12-05

## Scope completed in this increment

- Added Pixiv illustration source adapter and registered it in dependency injection. The project now registers 39 source adapters in total (37 original manga sources + Danbooru + Pixiv).
- Added user-controlled Pixiv login in the in-app browser using PKCE authorization-code flow. IllustrationHub does not ask the user to enter Pixiv credentials into its own form.
- Added token exchange, encrypted/platform secure-store persistence through the existing `SecureStore`, startup restore, and proactive refresh before source repository requests.
- Added Pixiv ranking and tag search, metadata details, multi-page artwork URL parsing, author/tags/publication date, view count, bookmark count, and original image headers.
- Extended Danbooru from single posts to ordered Pool albums. Pool detail returns post IDs; album images are fetched in bounded batches, then arranged in the Pool's declared post order.
- Added a dedicated full-screen illustration viewer with swipe navigation, pinch/pan zoom, page indicator, page slider, and image dimensions. Existing manga reader implementation and route remain unchanged.
- Routed Pixiv and Danbooru illustration details to the new viewer while retaining the legacy manga reader for manga.
- Added unit test coverage for Pixiv response mapping, multi-page image ordering, PKCE challenge construction, Danbooru Pool parsing, and Pool image order.

## Current limits / operational notes

- Pixiv App API behaviour and login acceptance can change independently of this code. The OAuth client credentials used by Pixiv's mobile flow are public app credentials, not secrets owned by IllustrationHub; refresh/access tokens are user-specific and are stored in the platform secure store. Never share exported token values.
- Pixiv requires the user to complete login from Settings > Plugin/source management before search can work. Without login, that source reports an authentication error; it does not prompt for an IllustrationHub password.
- Pixiv has a source adapter for rankings, tag search, detail, and multi-page images. It has not been live-tested against a Pixiv account in this environment.
- Danbooru Pool search/detail and image expansion are implemented. Pool result cards may have no cover until detail is opened because the Pool listing response may not include a representative image. Very large Pools are currently capped at 20 pages × 200 posts for automatic gallery expansion to bound memory and API usage.
- Danbooru is still treated as an adult/mixed-content source by the existing source-unlock mechanism, while its post query defaults to `rating:g`. The Pool mode does not apply a rating filter to the Pool listing endpoint; fetched posts are still subject to the site's Pool contents. Review a Pool before opening if its rating is uncertain.
- Danbooru requests are serialized to start at roughly one-second intervals and use a product-specific User-Agent. Danbooru's current API guidance asks clients to include the caller's Danbooru user ID in the User-Agent; a user-configurable account-ID field is not yet present and should be added before sustained or high-volume use. The app does not currently require Danbooru login for read-only requests.
- Illustration gallery uses network images directly and currently has no separate offline cache/download UI. Those are in the next P1 download-management phase.
- Cross-source search, advanced include/exclude tag controls, normalized multilingual tags, Windows client, and LAN sync remain future work.

## Validation

- Static import-path checks across Dart files: passed.
- Source registration, OAuth secure-store wiring, viewer-route wiring, and Pool-expansion wiring checks: passed.
- Changed-file delimiter sanity checks: passed.
- New unit tests added but not executed: this environment has neither `flutter` nor `dart` installed.
- `dart format`, `flutter analyze`, `flutter test`, Android APK build, actual Pixiv login, and live Danbooru API/device checks were not run.
