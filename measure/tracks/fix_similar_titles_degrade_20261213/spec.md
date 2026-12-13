# "More like this" must not 500 when TMDB hiccups — Spec

Opened 2026-12-13 from client-error triage: the TV logged
`HTTP 500 GET /api/series/58/similar :: {code: INTERNAL_ERROR, message: fetch failed, retryable: false}`
at 06:09 while the owner opened a series detail screen.

## Problem

`SimilarTitlesService.fetchList` turns any TMDB transport failure (`fetch failed`, DNS, abort) into the
route's 500, and every detail-screen open re-fetches TMDB: series detail needs a TVDB→TMDB `/find` plus
`/recommendations` + `/similar`. The payload is static for days, so one upstream hiccup makes the TV
see a server error and log telemetry noise. The previous occurrence (2026-12-06, 30 s receive timeout,
`P2`) already recorded the intended fix: *cache similar titles per media id and let the row hide
instead of erroring*.

The TV row already hides itself on a non-2xx (`similar_titles_row.dart`: `_failed → SizedBox.shrink`),
so the client needs no change — the server must stop treating a provider hiccup as a server fault.

## Fix

- Cache the annotated result per `MEDIA_TYPE:id` (TTL 6 h, small bounded map) so reopening a detail
  screen or a second viewer does not touch TMDB.
- On a provider/transport failure: serve a stale cached entry when one exists, otherwise return an
  empty list (the row hides) and log one warning naming the id and the reason. Keep `ValidationError`
  (missing TMDB id / missing API key) unchanged — that is a real configuration answer.

## Acceptance

- Red-first unit tests: second call served from cache with no extra TMDB request; provider failure
  yields `[]` (no throw) and a logged warning; stale cache is served when the refresh fails.
- `npx vitest run server/src/services/SimilarTitlesService.test.ts`, similar-titles route suite, and
  `npx tsc -p server/tsconfig.json --noEmit` clean.
- Deployed engine answers `GET /api/series/58/similar` with 200 and a non-empty `items` list while
  TMDB is healthy.
