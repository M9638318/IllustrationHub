# IllustrationHub Phase 2 — Thirteenth Increment

## Goal

Run Pixiv OAuth login in the device's default browser and return to IllustrationHub using Pixiv's `pixiv://account/login` callback.

## Changes

1. Removed the embedded WebView from `PixivLoginScreen`.
2. Opened the HTTPS Pixiv login URL with `LaunchMode.externalApplication`.
3. Registered `pixiv://account/login` on Android and iOS.
4. Added AppLinks stream and cold-start callback processing.
5. Persisted the PKCE verifier/state in Android Keystore / platform secure storage before browser handoff.
6. Exchanged callback codes through the existing Pixiv token endpoint and retained the original HTTPS `redirect_uri` expected by that endpoint.
7. Added a manual callback URL or code entry fallback for custom-scheme handler conflicts.
8. Added tests covering secure pending-session storage, successful custom-scheme callback, state mismatch rejection, HTTPS manual fallback, and unrelated links.

## Android test checklist

- Open Settings → Plugins → Pixiv → Login with OAuth.
- Confirm Pixiv opens in the Android system default browser, not an embedded WebView.
- Complete Pixiv login.
- If Android asks which application should open `pixiv://account/login`, select IllustrationHub.
- Confirm the browser returns to IllustrationHub and the OAuth status changes to authorized.
- Force-stop the app before returning from a browser login and verify that the cold-start callback can still complete the OAuth exchange.
- If another Pixiv client claims the custom URI, use the manual callback fallback shown on the login screen.

## Limitations

The custom URI scheme `pixiv://` can be registered by multiple apps. Android may display an app chooser or honor an existing preferred handler. IllustrationHub cannot override another app's user-selected default. The manual callback fallback is provided for that case.
