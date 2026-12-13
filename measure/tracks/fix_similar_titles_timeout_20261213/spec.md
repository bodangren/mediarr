# Detail-screen TMDB calls must finish inside the TV's 30 s budget — Spec

Opened 2026-12-13 from client-error triage: `HTTP network GET /api/series/26/similar :: request took
longer than 0:00:30 to receive data` (The Big Bang Theory, which has no `tmdbId`, so series detail
needs TVDB→TMDB `/find` plus `/recommendations` + `/similar` — up to three TMDB round trips).

## Problem

The engine's `HttpClient` default timeout is 30 s per request, so a slow TMDB could keep
`/api/series/:id/similar` busy for 30 s (90 s for three sequential calls) — longer than the client's
own 30 s `receiveTimeout`. The 2026-12-13 GET retry added for the DNS flake doubles the worst case
(30 s + 250 ms + 30 s). The row is decorative: it must hide long before the detail screen gives up.

## Fix

- `HttpClient.get` accepts a per-request `timeoutMs` (default stays `this.timeout`).
- `SimilarTitlesService` passes an 8 s budget for every TMDB call, so the worst case (8 s + 250 ms
  retry + 8 s) stays inside the TV's 30 s window and the cache/degrade path turns a slow TMDB into an
  empty row instead of a client-visible hang.

## Acceptance

- `HttpClient.test.ts`: a per-request `timeoutMs` shorter than the client default aborts in
  well under a second and is not retried.
- `SimilarTitlesService.test.ts`: every TMDB call is issued with `timeoutMs: 8000`.
- `npx vitest run server/src/indexers/HttpClient.test.ts server/src/services/SimilarTitlesService.test.ts`
  and `npx tsc -p server/tsconfig.json --noEmit` clean.
- Deployed: a cold `/api/series/26/similar` answers in ≤ ~16 s absolute worst case, and in practice
  from cache in milliseconds.
