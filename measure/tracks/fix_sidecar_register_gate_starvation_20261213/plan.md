# Sidecar registration vs the heavy-job gate — Plan

Spec: `spec.md`.

## Phase 1 — Let a deferred register sweep run when the gate frees [checkpoint: TBD]

- [x] Task: Write the failing gate-retry tests (Red) — c0600399
      `HeavyJobGate.test.ts`: a deferred `runExclusiveHeavyJob(..., { retryOnIdle: true })` must run
      its body after the holder releases; a plain deferred job must still not run (regression guard);
      repeated deferrals with retry must queue exactly one retry (dedupe).
- [x] Task: Implement the idle-retry gate path (Green) — c0600399
      `HeavyJobGate.onIdle` + `runExclusiveHeavyJob(..., { retryOnIdle })`; wire
      `subtitle-sidecar-register` through `scheduleHeavy(..., { retryOnIdle: true })` and log the
      retry. No other heavy job changes behaviour.
- [x] Task: Verify — Phase 1 — c0600399
      `npx vitest run server/src/services/HeavyJobGate.test.ts` and
      `server/src/services/LibraryScanService.sidecar.test.ts`; `npx tsc -p server/tsconfig.json --noEmit`.
- [x] Task: Deploy and verify in the library — c0600399
      Restart `mediarr.service` on the fixed build; confirm the engine is active and the next
      subtitle-sync-heavy window registers the pending American Dad S04E09/E10 sidecars
      (`VariantSubtitleTrack` rows > 0) without waiting for the 18:00 scan; capture the retry log line.
      Deployed 03:07:31 (`active`). Live: 03:13:00 tick deferred by subtitle-sync (133 ms) → retry
      queued; 03:20:09 `subtitle-sidecar-register: retrying after the gate freed`; 03:20:20 sweep
      11,325 ms / 4,389 variants → **3 tracks registered**; read-only DB shows E09 zho 48,304 B,
      E10 29,385 B, E11 44,241 B (EXTERNAL) — E11 only 5 min after its sidecar was written, E09
      registered while the ASR window was still running (previously the 18:00 scan).
- [x] Task: Record the friction removal in `device-20261107/friction-ledger.jsonl`, update
      `measure/tracks.md`, and archive this track.
