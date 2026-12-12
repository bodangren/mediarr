# The nightly library scan must obey the heavy-job gate — Plan

Spec: `spec.md`.

## Phase 1 — Gate the daily library scan [checkpoint: a0f1b64a]

- [x] Task: Write the failing gate test (Red) — a0f1b64a
      `Scheduler.test.ts`: `scheduleLibraryScan(..., { gate, retryOnIdle: true })` must not call
      `scanAll` while another job holds the gate, and must call it once after the holder releases;
      the no-gate path keeps its existing assertion.
- [x] Task: Implement the gate-wrapped scan (Green) — a0f1b64a
      `Scheduler.scheduleLibraryScan` accepts an optional `{ gate, retryOnIdle }` and runs the scan
      body through `runExclusiveHeavyJob`; `serviceContainer` passes `heavyJobGate` with
      `retryOnIdle: true`.
- [x] Task: Verify — Phase 1 — a0f1b64a
      `npx vitest run server/src/services/Scheduler.test.ts server/src/services/HeavyJobGate.test.ts`;
      `npx tsc -p server/tsconfig.json --noEmit`.
- [x] Task: Deploy and verify on the live engine — a0f1b64a
      Restarted only after `GET /api/playback/session` reported `playing:false` (owner finished the movie).
      Live 2026-12-13 07:00:25: `Library scan scheduled daily at 2 AM.` from the new process (PID 3863442),
      health 200 in 5.4 ms; the scheduled 02:00 run now goes through `runExclusiveHeavyJob`, so it can no
      longer appear beside `subtitle-sync` in a 10 s stall line. A deferral would log
      `library-scan: retrying after the gate freed.`
- [x] Task: Record the finding in `measure/tech-debt.md`, update `measure/tracks.md`, and archive
      this track — a0f1b64a
      Tech-debt section and registry row written (`44e04f32` / `16b3388e`); archive per the workflow.
