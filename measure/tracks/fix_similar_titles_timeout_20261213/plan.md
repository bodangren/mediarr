# Detail-screen TMDB calls must finish inside the TV's 30 s budget — Plan

Spec: `spec.md`.

## Phase 1 — Bound the TMDB call budget [checkpoint: pending]

- [~] Task: Add the failing timeout tests (Red)
      `HttpClient.test.ts`: per-request `timeoutMs` aborts in < 1 s and is not retried;
      `SimilarTitlesService.test.ts`: TMDB calls are issued with `timeoutMs: 8000`.
- [ ] Task: Implement the per-request budget (Green)
      `HttpClient.get({ timeoutMs })`; `SimilarTitlesService` uses `TMDB_CALL_TIMEOUT_MS = 8s`.
- [ ] Task: Verify — Phase 1
      `npx vitest run server/src/indexers/HttpClient.test.ts server/src/services/SimilarTitlesService.test.ts`;
      `npx tsc -p server/tsconfig.json --noEmit`.
- [ ] Task: Deploy and verify live
      Restart only when `GET /api/playback/session` reports `playing:false`; time a cold
      `GET /api/series/26/similar` (must stay well under 30 s) and confirm the cache answers in ms.
- [ ] Task: Update `measure/tech-debt.md` / `measure/tracks.md`, archive this track.
