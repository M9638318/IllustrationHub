# IllustrationHub Phase 2 — Fifteenth Increment

## Version

- App version: `1.4.1+22`
- Based on: Fourteenth increment (`1.4.1+21`)

## User-reported behavior

In aggregate mode, most enabled sources showed `0 条`, while a small number (for example JM) returned results for a multi-tag AND query such as `日常` + `搞笑`.

## Root cause identified from the source adapters

The search coordinator previously sent each selected label to every source through the same generic `searchManga()` path. This assumed that every source's ordinary search endpoint indexed tags. That assumption is incorrect:

- Some adapters search titles/authors/keywords only.
- Some adapters have a real tag index or a dedicated `field=tags` selector.
- Some APIs understand a multi-tag AND expression directly; others require separate tag requests and result-ID intersection.

As a concrete example, Manwaye's `/api/search` endpoint supports `keyword`, `author`, and `tags`, but the old coordinator passed an empty filter map. It therefore used the default `keyword` field instead of the tag field.

## Changes

1. Added `DetailTagSearchMode` to source adapters:
   - `nativeAnd`: one source-native multi-tag AND request.
   - `perTagIntersection`: one request per selected tag, followed by result-ID intersection.
   - `unsupported`: no verified tag-search endpoint; the source is skipped for tag-chip searches.
2. Declared tag-search behavior for current adapters:
   - Native AND: Pixiv, Danbooru.
   - Per-tag intersection: JM, Manwaye, Hitomi, E-Hentai, NHentai, ManhuaGui mobile, CopyManga.
3. Fixed Manwaye tag search by passing `field=tags` to its API adapter. ManhuaGui mobile now uses its `/list/{category}/` topic endpoint, and CopyManga uses its existing `/comics?theme=...` endpoint for category-backed tag searches. Common cross-source aliases map `日常` to `生活` and `搞笑` to each site’s closest topic category. These two category aliases are practical genre equivalents, not a claim that the source stores those exact Chinese tag strings.
4. Pixiv and Danbooru keep Chinese labels in the UI. When their local SQLite dictionaries are installed, query terms are mapped to the source-native tag keys required by those APIs. Other supported Chinese-language sources continue receiving Chinese terms.
5. Title/keyword-only adapters such as ManhuaGui mobile and CopyManga now search through their topic/category filters for tags that exist in their category maps. Unknown tags are explicitly marked unsupported instead of being sent to title search.
6. Added tests for source capability declarations, Manwaye's `field=tags`, native-AND query construction, source-native English tag syntax, per-tag intersection, and unsupported-source handling.

## Scope and limitations

This does not claim that every configured source supports tags. Most current manga adapters only expose title/keyword search; they need a real tag endpoint, a verified tag-search parameter, or a separate metadata-indexing implementation before strict tag AND can be enabled safely. Ordinary free-text search remains available through the normal search box.

The declared modes are based on the current adapter request formats and source-code behavior. They have not been live-verified against every remote site in this environment.

## Verification

- Static inspection of the modified adapter, cubit, UI, and test files completed.
- ZIP integrity is checked after packaging.
- Flutter `test`, `analyze`, and Android APK build were not run because this environment does not have Flutter/Dart SDK installed.
