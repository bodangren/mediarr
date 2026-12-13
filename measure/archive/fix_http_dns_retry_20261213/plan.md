# The engine must survive a one-second DNS hiccup — Plan

Spec: `spec.md`.

## Phase 1 — Single GET retry on transport failures [checkpoint: 6f7d9766]

- [x] Task: Add the failing/covering transport-retry tests — 6f7d9766
      `server/src/indexers/HttpClient.test.ts` (new file): DNS failure then success retries once;
      two failures surface the error; HTTP 404 is not retried; POST is not retried; our own
      `AbortError` timeout is not retried.
- [x] Task: Implement the single retry in `HttpClient.get` — 6f7d9766
      `get` delegates to `getOnce`; retry after 250 ms only for origin-unreached transport errors.
- [x] Task: Verify — Phase 1 — 6f7d9766
      `npx vitest run server/src/indexers/HttpClient.test.ts` (5 passed) and
      `npx tsc -p server/tsconfig.json --noEmit`.
- [x] Task: Deploy and verify live — 6f7d9766
      Engine restarted 15:09 while playback was idle; `GET /api/series/58/similar` returned **12 items**
      three times (previously `[]`/500 during the resolver flake), `/api/movies/1/similar` 200 in 2.4 s,
      and the cached series call answered in 36 ms with no degradation warnings.
- [x] Task: Record the resolver finding in `measure/tech-debt.md`, update `measure/tracks.md`, archive
      this track — 6f7d9766
