# IllustrationHub 1.4.1+17

## Danbooru Cloudflare / API client identification

- Danbooru User-Agent now follows the official API guidance by using a unique IllustrationHub client identifier and (when configured) the user's numeric Danbooru ID.
- Added Settings → Plugin Management → Danbooru → API Settings for configuring and persisting the numeric user ID.
- Added an in-app Danbooru browser-verification entry; cookies are kept in the existing per-source secure auth storage.
- Native Danbooru API requests now use the shared WebView fetch transport to retain the browser session and TLS context. The visible verification WebView and headless API WebView use the same Danbooru client User-Agent.
- WebView-mediated requests now detect Cloudflare challenge pages (including HTTP 200 interstitials) and return the same typed Cloudflare exception as Dio requests.
- Added tests for User-Agent formatting, ID validation, cookie preservation, and WebView/Cloudflare transport flags.

## Verification status

- ZIP integrity and static source checks pass.
- Flutter/Dart SDK is not installed in the packaging environment; `flutter analyze`, `flutter test`, and APK builds were not executed.
