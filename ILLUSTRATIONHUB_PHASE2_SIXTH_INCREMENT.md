# IllustrationHub Phase 2 — Sixth increment

Date: 2026-12-06

## Scope

This increment continues from `IllustrationHub_reader_scroll_optimization_v2.zip` and preserves the existing reader, Pixiv/Danbooru adapters, local dictionaries, downloads, favorites, and search UI structure.

## Implemented

### 1. Tag category-aware autocomplete
- Added an asynchronous, debounced tag suggestion input to the advanced search include/exclude fields.
- Suggestions are queried on demand from the existing SQLite dictionaries; the app does not load the full dictionaries into memory.
- Chinese, Japanese/native, and English names are searched through `name`, `cn_name`, and `en_name` where available.
- Suggestions show the unified Chinese name, native tag, English name, category labels, and source popularity count.
- Category selector filters suggestions by category. Pixiv's comma-separated text categories (e.g. General, Character, Design) and Danbooru's numeric category IDs are handled separately, according to their upstream schemas.
- User-defined aliases can also appear as suggestions even before the large dictionaries are installed.

### 2. Native-tag translation for aggregate search
- Every source request in single-source and aggregate search, including pagination and retry, now asks the dictionary store to translate exact tag tokens for that source.
- Pixiv queries use the matching Pixiv `name`; Danbooru queries use the matching Danbooru `name`.
- Comma/Chinese-comma/semicolon-separated Chinese tags are translated individually and joined into the space-separated tag expression expected by these two adapters.
- Multi-word English tag names are checked as a whole before token-level fallback.
- Unknown free text is preserved. Sources other than Pixiv and Danbooru continue receiving the original query.
- If the relevant SQLite dictionary is not installed, the app does not claim that a Chinese tag was translated; the autocomplete input tells the user to install the dictionary.

### 3. Secure per-source Cookie handling
- Existing generic source login dialog now includes a Cookie editor.
- Supports saving/replacing, basic website reachability check, and clearing only the Cookie without deleting other login tokens.
- Cookie, token, password, secret, and authorization fields are moved into `SecureStore`; the ordinary JSON auth record stores only source IDs and non-sensitive metadata.
- Legacy credentials previously stored in ordinary local auth data are migrated to secure storage on initialization.
- Existing WebView and source login data flows continue using `AuthStore`, so they inherit secure persistence.
- A stored Cookie is applied through `MangaSource.extraHeaders` on source requests. `hasCookie` avoids repeatedly blocking source selection when a user has supplied a Cookie; it is not presented as proof that the session is valid.

### 4. Bounded network retries
- GET requests retry transient connection/receive/send timeouts, connection errors, HTTP 429, and HTTP 5xx at most twice.
- HTTP 429 honors numeric `Retry-After` (bounded to 1–10 seconds) or uses a conservative backoff.
- HTTP 401/403 and POST requests are not automatically retried.
- Cookie reachability check distinguishes likely auth rejection from network timeout. It explicitly warns that Cookie cannot fix DNS, proxy, route, server latency, or rate limiting.

## Important limitations
- Cookie login is only a compatibility option for sources whose web/API endpoints accept the supplied Cookie. It does not bypass CAPTCHA, paywalls, permissions, or anti-bot protections.
- Pixiv continues to use its existing OAuth/PKCE token flow; a browser Cookie is not a substitute for Pixiv OAuth.
- Cloudflare cookies can be TLS/browser-fingerprint-bound; a Cookie pasted into a normal Dio request may not work for sources requiring the WebView fetch path.
- The Cookie reachability check only proves that the site responded; a 200 response does not prove the account session is authenticated.
- Category selection currently filters the autocomplete candidate list, not already-fetched result cards. Actual result matching still uses the selected required/excluded tags and existing local tag normalization.
- Only Pixiv and Danbooru have source-native Chinese tag translation in this increment. Other sources retain their existing keyword behavior.

## Tests and validation
- Added secure-auth storage tests covering secure persistence, restart restore, and clearing Cookie without deleting other tokens.
- Added HTTP client tests covering bounded transient GET retry and no retry for POST.
- ZIP archive integrity and static internal import/delimiter checks were run after editing.
- Flutter/Dart SDK is not installed in this environment. `dart format`, `flutter analyze`, `flutter test`, Android Gradle compilation, APK generation, and physical-device verification were not run. No compile or device-test success is claimed.
