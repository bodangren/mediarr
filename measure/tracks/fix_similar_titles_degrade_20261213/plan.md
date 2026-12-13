# "More like this" must not 500 when TMDB hiccups — Plan

Spec: `spec.md`.

## Phase 1 — Cache + degrade [checkpoint: pending]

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
- [ ] Task: Deploy and verify live
      PENDING: the owner was watching (`playing:true`) at commit time; restart only when `GET /api/playback/session` reports `playing:false`; probe
      `GET /api/series/58/similar` and `/api/movies/:id/similar` for 200 + items.
- [ ] Task: Update `measure/tech-debt.md` / `measure/tracks.md`, archive this track.
