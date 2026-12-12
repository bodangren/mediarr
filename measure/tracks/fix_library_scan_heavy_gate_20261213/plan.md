# The nightly library scan must obey the heavy-job gate — Plan

Spec: `spec.md`.

## Phase 1 — Gate the daily library scan [checkpoint: pending]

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
- [ ] Task: Deploy and verify on the live engine
      PENDING: the owner was watching (movie 208, `playing:true`) at commit time, so the restart is deferred to
      the first idle 30-minute tick. Restart only when `GET /api/playback/session` reports `playing:false`; confirm a deferral
      retry line for `library-scan` and that no `[event-loop] stalled` line names `library-scan`
      together with another heavy job.
- [ ] Task: Record the finding in `measure/tech-debt.md`, update `measure/tracks.md`, and archive
      this track. (tech-debt + tracks.md written in `44e04f32`; archive waits for the deploy task.)
