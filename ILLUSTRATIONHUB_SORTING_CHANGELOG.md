# IllustrationHub search sorting update

This update adds a compact sort selector to the existing search screen without redesigning the UI.

Options:
- Default/source order
- Click/view count (descending)
- Like count (descending)
- Download count (descending)
- Publication/update time (newest first)

Implementation notes:
- Sorting is client-side over results currently loaded in memory. Newly loaded pages are included in the sorted view.
- In aggregate mode, results remain grouped by source and are sorted within each source group to preserve the existing layout.
- Missing metrics are placed after records with known values. If the loaded results do not expose a selected metric, the UI displays a short notice rather than fabricating values.
- `MangaSummary` now has optional `viewCount`, `likeCount`, and `downloadCount` fields. Null means the source did not provide that metric.
- The existing PicaComic parser now maps its actual `likesCount`/`totalLikes` field to `likeCount`.
- Update-time sorting uses the existing `updateTime` field and recognizes ISO timestamps and common YYYY-MM-DD / YYYY年MM月DD日 forms.

Build/test note: Flutter/Dart SDK is not installed in the editing environment, so this source update has not been compiled or run on a device here. Run `flutter pub get`, `flutter test`, and an Android debug build in the local Flutter environment.
