# Spec — TV parity for "request missing parts", season requests and "similar" titles

## Owner direction (2026-11-29)

> *"The TV client is the only interface I use."*

The three library features from 2026-11-28 shipped only to the web SPA:
`POST /api/collections/:id/search` (request missing collection parts), the season
request routes, and TMDB similar titles. The owner tested the TV client and saw
none of them. Delivery means the TV screens, not SPA parity.

## Delivered on the TV client

- **Collection — request missing parts**: `CollectionDetailScreen` header gets a
  focusable **Request missing** action (D-pad reachable, first focus still the
  movie grid) that calls the collection request endpoint and reports
  "Requested N movie(s), S search(es) queued" or "Collection is complete".
- **Series / season — request missing parts**: the series `Manage` menu gains
  **Request missing seasons** (monitor every season + episodes, hand the series
  to the search worker) and the season context menu gains **Request missing
  episodes**; both report the monitored episode count and refresh the detail.
- **Similar titles**: a new `SimilarTitlesRow` on movie and series detail
  screens ("More like this") loads TMDB similar titles with an **In library /
  Missing** badge. In-library tiles open the local title; missing movies offer a
  context action **Request movie** (add + search now). Missing series are shown
  honestly as missing (a series needs its TVDB identity, which the TV cannot
  invent from a TMDB id).
- The Flutter API client gains `requestCollectionMissing`, `requestSeason`,
  `requestMissingSeasons` and `getSimilarTitles`, with pure endpoint-mapping
  helpers (`library_request_paths.dart`) and unit tests.

## Acceptance

- `flutter analyze` clean; full TV suite green (630 tests).
- APK built, published and installed (159-numbered build or next available),
  launcher re-asserted.
- Live: collection request and season request report counts; similar rows on a
  movie and a series detail render with availability.
