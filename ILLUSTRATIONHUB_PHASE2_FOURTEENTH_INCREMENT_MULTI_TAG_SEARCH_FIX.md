# IllustrationHub 1.4.1+21 — Multi-tag search fix

## Problem
Detail-page multi-select tag searches could return zero results even when individual tag searches worked. The previous implementation sent a space-joined query to each source and then required exact normalized tag metadata in each search summary. Sources may interpret multiword queries as phrases/OR searches and often omit tags from search cards.

## Changes
- Keep canonical Chinese labels as the query language.
- For detail-page multi-tag searches, query each selected Chinese tag independently for each enabled source.
- Intersect result IDs per source to enforce AND semantics without depending on incomplete search-card tag metadata.
- Do not apply a second exact required-tag metadata filter to these already-intersected results. Other advanced filters (excluded tags, author, work type, dates) remain active.
- Apply the same per-tag intersection helper to aggregate search, single-source search, refresh, pagination and per-source retry.
- Add a regression test with empty summary tag metadata proving only IDs present in every individual tag result remain.

## Validation
- ZIP integrity and source-level static checks performed.
- Flutter/Dart SDK unavailable in the build environment; `flutter test`, `flutter analyze`, and APK build have not been run.
