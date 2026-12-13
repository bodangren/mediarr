# Detail-screen TMDB calls must finish inside the TV's 30 s budget — Plan

Spec: `spec.md`.

## Phase 1 — Bound the TMDB call budget [checkpoint: 4ac88f9c]

- [x] Task: Add the failing timeout tests (Red) — 4ac88f9c
      `HttpClient.test.ts`: per-request `timeoutMs` aborts in < 1 s and is not retried;
      `SimilarTitlesService.test.ts`: TMDB calls are issued with `timeoutMs: 8000`.
- [x] Task: Implement the per-request budget (Green) — 4ac88f9c
      `HttpClient.get({ timeoutMs })`; `SimilarTitlesService` uses `TMDB_CALL_TIMEOUT_MS = 8s`.
- [x] Task: Verify — Phase 1 — 4ac88f9c
      `npx vitest run server/src/indexers/HttpClient.test.ts server/src/services/SimilarTitlesService.test.ts`;
      `npx tsc -p server/tsconfig.json --noEmit`.
- [x] Task: Deploy and verify live — 4ac88f9c
      Restarted 2026-12-13 20:00 after `playing:false`; health 200 in 2 ms. Cold
      `GET /api/series/26/similar` returned 200 in **8.01 s** (the 8 s TMDB budget, then the degrade
      path) instead of hanging past the TV's 30 s window; the engine logged
      `similar titles(SERIES:26): This operation was aborted; hiding the row` and the detail screen
      gets an empty row. TMDB was reachable from Node at the same time (401 in 1.1 s), so the abort is
      the engine's own budget doing its job on a slow provider, not a broken route.
- [x] Task: Update `measure/tech-debt.md` / `measure/tracks.md`, archive this track — 4ac88f9c
