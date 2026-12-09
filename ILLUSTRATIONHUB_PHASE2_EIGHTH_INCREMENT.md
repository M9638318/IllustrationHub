# IllustrationHub Phase 2 — Eighth Increment

## Detail-page tag search uses Chinese canonical labels

- Clicking or multi-selecting tags from a work detail page now resolves available source-native/English/Japanese names to the app’s unified Chinese label before navigation.
- The tag-driven global search submits those Chinese labels to every enabled source; it no longer translates them back into English/Japanese/native tag names per source.
- The search request joins selected Chinese tag terms with spaces for endpoint compatibility. The search field and required-tag filter keep comma-separated labels for readability.
- Strict client-side AND filtering remains enabled: every returned work must contain all selected tags after normalization.
- When a tag has no Chinese mapping in the built-in, user, or downloaded dictionary, its original spelling is preserved rather than inventing a translation.
- Normal manually submitted keyword searches retain the existing per-source dictionary translation behavior.

## Validation

- Updated tag-driven search tests to expect Chinese query strings at the repository boundary.
- Added a fallback test for unknown tags and a normalizer test for canonical Chinese labels.
- ZIP integrity and static source checks are run for this delivery. Flutter analyze, Flutter tests, and APK compilation require a Flutter/Dart SDK and are not claimed unless executed separately.
