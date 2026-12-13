# "More like this" must not 500 when TMDB hiccups — Plan

Spec: `spec.md`.

## Phase 1 — Cache + degrade [checkpoint: 6f7d9766]

- [x] Task: Write the failing cache/degrade tests (Red) — 79a2cb7a
      `SimilarTitlesService.test.ts`: cache hit avoids a second TMDB round trip; a failing TMDB fetch
      returns `[]` instead of throwing and logs a warning; a stale cache entry is served when the
      refresh fails.
- [x] Task: Implement the TTL cache and graceful degrade (Green) — 79a2cb7a
      Per-`MEDIA_TYPE:id` cache (6 h, bounded), stale-on-error, `[]` + one warning when there is
      nothing to serve; `ValidationError` unchanged.
- [x] Task: Verify — Phase 1 — 79a2cb7a
      `npx vitest run server/src/services/SimilarTitlesService.test.ts` (+ route suite);
      `npx tsc -p server/tsconfig.json --noEmit`.
- [x] Task: Deploy and verify live — 79a2cb7a
      Engine restarted 15:09 while playback was idle. `GET /api/series/58/similar` returned **12 items**
      three times (it returned `[]`/500 during the resolver flake), `/api/movies/1/similar` answered 200
      in 2.4 s, and the repeat series call came from the cache in **36 ms** with no degradation warnings.
      The remaining live `fetch failed` turned out to be a host DNS flake, fixed in track
      `fix_http_dns_retry_20261213` (`6f7d9766`).
- [x] Task: Update `measure/tech-debt.md` / `measure/tracks.md`, archive this track — 79a2cb7a
